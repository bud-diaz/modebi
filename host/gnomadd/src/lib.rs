pub mod apps;
pub mod auth;
pub mod desktop_server;
#[cfg(unix)]
pub mod display;
#[cfg(windows)]
#[path = "display_windows.rs"]
pub mod display;
#[cfg(unix)]
pub mod dock_placement;
pub mod files;
#[cfg(unix)]
pub mod geometry;
#[cfg(windows)]
#[path = "geometry_windows.rs"]
pub mod geometry;
pub mod launch;
pub mod pairing;
pub mod platform;
#[cfg(unix)]
pub mod rotate;
#[cfg(windows)]
#[path = "rotate_windows.rs"]
pub mod rotate;
pub mod session;
pub mod terminal;

use apps::{discover_apps, DesktopApp};
use auth::require_bearer;
use axum::{
    body::Bytes,
    extract::{ws::WebSocketUpgrade, Path, Query, State},
    http::{HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use desktop_server::{DesktopServerService, DesktopSessionError};
use display::{DisplayError, DisplayService, DisplayStatus};
use files::{FileError, FileService};
use geometry::GeometryService;
#[cfg(unix)]
use launch::GtkLaunchBackend;
#[cfg(windows)]
use launch::ShellLaunchBackend;
use launch::{LaunchBackend, LaunchError, LaunchService};
use pairing::{PairingExchangeError, PairingManager};
use rotate::{RotateError, RotateService};
use serde::{Deserialize, Serialize};
use session::SessionControlSupport;
use std::{path::PathBuf, sync::Arc};
use terminal::{TerminalError, TerminalManager};
use tower_http::trace::TraceLayer;

#[derive(Clone)]
pub struct AppState {
    pairing: Arc<PairingManager>,
    app_dirs: Vec<PathBuf>,
    launch: Arc<LaunchService>,
    files: Arc<FileService>,
    terminal: Arc<TerminalManager>,
    session_control: SessionControlSupport,
    display: Arc<DisplayService>,
    geometry: Arc<GeometryService>,
    rotate: Arc<RotateService>,
    desktop_server: Arc<DesktopServerService>,
}

impl AppState {
    pub fn new(
        pairing: Arc<PairingManager>,
        app_dirs: Vec<PathBuf>,
        file_root: PathBuf,
    ) -> Result<Self, FileError> {
        let launch = Arc::new(LaunchService::new(
            app_dirs.clone(),
            detected_launch_backend(),
        ));
        let terminal = Arc::new(TerminalManager::new(file_root.clone()));
        Ok(Self {
            pairing,
            app_dirs,
            launch,
            files: Arc::new(FileService::new(file_root)?),
            terminal,
            session_control: SessionControlSupport::detect(),
            display: Self::new_display(),
            geometry: Self::new_geometry(),
            rotate: Self::new_rotate(),
            desktop_server: Self::new_desktop_server(),
        })
    }

    pub fn with_launch_service(
        pairing: Arc<PairingManager>,
        app_dirs: Vec<PathBuf>,
        launch: Arc<LaunchService>,
        file_root: PathBuf,
    ) -> Result<Self, FileError> {
        let terminal = Arc::new(TerminalManager::new(file_root.clone()));
        Ok(Self {
            pairing,
            app_dirs,
            launch,
            files: Arc::new(FileService::new(file_root)?),
            terminal,
            session_control: SessionControlSupport::detect(),
            display: Self::new_display(),
            geometry: Self::new_geometry(),
            rotate: Self::new_rotate(),
            desktop_server: Self::new_desktop_server(),
        })
    }

    pub fn with_services(
        pairing: Arc<PairingManager>,
        app_dirs: Vec<PathBuf>,
        launch: Arc<LaunchService>,
        files: Arc<FileService>,
        terminal: Arc<TerminalManager>,
    ) -> Self {
        Self {
            pairing,
            app_dirs,
            launch,
            files,
            terminal,
            session_control: SessionControlSupport::detect(),
            display: Self::new_display(),
            geometry: Self::new_geometry(),
            rotate: Self::new_rotate(),
            desktop_server: Self::new_desktop_server(),
        }
    }

    /// Cheap and synchronous, like `new_display`/`new_geometry` -- actually
    /// starting the listener (a real port bind and DXGI probe) only happens
    /// via [`Self::enable_desktop_server`], which only `main.rs` calls.
    fn new_desktop_server() -> Arc<DesktopServerService> {
        #[cfg(windows)]
        let state_dir = platform::state_dir().unwrap_or_else(|| PathBuf::from("."));
        #[cfg(not(windows))]
        let state_dir = PathBuf::new();
        DesktopServerService::new(state_dir)
    }

    /// Starts the real desktop-server listener (Windows only; a no-op on
    /// other platforms). Constructing `AppState` must never do this itself,
    /// since every test in this crate also goes through `AppState::new`.
    pub fn enable_desktop_server(&self) {
        self.desktop_server.enable();
    }

    fn new_display() -> Arc<DisplayService> {
        let service = Arc::new(DisplayService::detect());
        if service.pending_recovery() {
            if let Ok(runtime) = tokio::runtime::Handle::try_current() {
                let recovery = Arc::clone(&service);
                runtime.spawn(async move {
                    if let Err(error) = recovery.recover().await {
                        tracing::warn!(%error, "display mode crash recovery deferred");
                    }
                });
            }
        }
        service
    }

    fn new_geometry() -> Arc<GeometryService> {
        Arc::new(GeometryService::detect())
    }

    /// Like `new_display`: a rotation left behind by a crash is put back as
    /// soon as no RDP client is connected.
    fn new_rotate() -> Arc<RotateService> {
        let service = Arc::new(RotateService::detect());
        if service.is_active() {
            if let Ok(runtime) = tokio::runtime::Handle::try_current() {
                let recovery = Arc::clone(&service);
                runtime.spawn(async move {
                    if let Err(error) = recovery.recover().await {
                        tracing::warn!(%error, "primary rotation crash recovery deferred");
                    }
                });
            }
        }
        service
    }

    /// Override the host display service for an isolated test/backend.
    pub fn set_display_service(&mut self, display: Arc<DisplayService>) {
        self.display = display;
    }

    /// Override the host geometry service for an isolated test/backend.
    pub fn set_geometry_service(&mut self, geometry: Arc<GeometryService>) {
        self.geometry = geometry;
    }

    /// Override the primary-rotation service for an isolated test/backend.
    pub fn set_rotate_service(&mut self, rotate: Arc<RotateService>) {
        self.rotate = rotate;
    }
}

fn detected_launch_backend() -> Arc<dyn LaunchBackend> {
    #[cfg(unix)]
    {
        Arc::new(GtkLaunchBackend::detect())
    }
    #[cfg(windows)]
    {
        Arc::new(ShellLaunchBackend::detect())
    }
}

fn host_platform() -> &'static str {
    #[cfg(unix)]
    {
        "linux"
    }
    #[cfg(windows)]
    {
        "windows"
    }
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct HealthResponse {
    status: &'static str,
    service: &'static str,
    version: &'static str,
    auth_required: bool,
    platform: &'static str,
    desktop_server: &'static str,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct CapabilitiesResponse {
    platform: &'static str,
    desktop_server: &'static str,
    app_discovery: bool,
    app_launch: &'static str,
    files: &'static str,
    terminal: &'static str,
    session_control: &'static str,
    display_mode: &'static str,
    /// Whether Not-Desk can rotate the physical primary monitor instead of
    /// adding a virtual one (Linux, `gdctl` present, not disabled).
    display_rotate: &'static str,
    /// Live, not a capability: whether the secure desktop (UAC consent
    /// prompt, Win+L lock screen) is currently blocking capture on the
    /// active desktop-server connection, if any. Always `false` on Linux
    /// and whenever there's no active capture attempt -- a client polling
    /// this mid-session can show a truthful waiting state instead of a
    /// frozen or black Desktop tab.
    secure_desktop_active: bool,
}

#[derive(Debug, Deserialize)]
struct PairRequest {
    code: String,
}

#[derive(Debug, Deserialize, Default)]
struct ListFilesQuery {
    path: Option<String>,
}

#[derive(Debug, Deserialize)]
struct ReadFileRequest {
    path: String,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct CreateTerminalRequest {
    acknowledge_host_control: bool,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct PairResponse {
    token: String,
    token_type: &'static str,
    /// Present only when the desktop server is supported (Windows) and its
    /// listener has finished starting; absent on Linux and omitted entirely
    /// for older clients that don't expect it.
    #[serde(skip_serializing_if = "Option::is_none")]
    desktop_server: Option<PairDesktopServerResponse>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct PairDesktopServerResponse {
    port: u16,
    username: String,
    password: String,
    cert_fingerprint: String,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct LaunchResponse {
    status: &'static str,
    app_id: String,
}

#[derive(Debug, Serialize)]
struct ErrorResponse {
    error: &'static str,
    message: &'static str,
}

pub fn router(state: Arc<AppState>) -> Router {
    Router::new()
        .route("/v1/health", get(health))
        .route("/v1/pair", post(pair))
        .route("/v1/capabilities", get(capabilities))
        .route(
            "/v1/display/mode",
            get(get_display_mode).post(set_display_mode),
        )
        .route("/v1/desktop/session", post(prepare_desktop_session))
        .route("/v1/apps", get(apps))
        .route("/v1/apps/:id/launch", post(launch_app))
        .route("/v1/files", get(list_files))
        .route("/v1/files/read", post(read_file))
        .route("/v1/files/write", post(files_write_unsupported))
        .route("/v1/terminal/sessions", post(create_terminal))
        .route("/v1/terminal/sessions/:id/stream", get(stream_terminal))
        .route("/v1/session/terminate", post(terminate_session))
        .layer(TraceLayer::new_for_http())
        .with_state(state)
}

async fn health(State(state): State<Arc<AppState>>) -> Json<HealthResponse> {
    Json(HealthResponse {
        status: "ok",
        service: "gnomadd",
        version: env!("CARGO_PKG_VERSION"),
        auth_required: true,
        platform: host_platform(),
        desktop_server: state.desktop_server.status().await.status,
    })
}

async fn pair(
    State(state): State<Arc<AppState>>,
    Json(request): Json<PairRequest>,
) -> Result<Json<PairResponse>, PairHttpError> {
    let token = state.pairing.exchange_code(&request.code).await?;
    // Generated/rotated here (not at `/v1/capabilities` time) so every
    // successful pair -- first-time or re-pair -- gets fresh credentials, per
    // HANDOFF-windows.md's "rotated on re-pair" decision. `None` if the
    // listener hasn't finished starting yet (a brief window right after the
    // daemon starts) or on Linux, where there's no desktop server at all.
    let desktop_server =
        state
            .desktop_server
            .rotate()
            .await
            .map(|info| PairDesktopServerResponse {
                port: info.port,
                username: info.username,
                password: info.password,
                cert_fingerprint: info.cert_fingerprint,
            });
    Ok(Json(PairResponse {
        token,
        token_type: "Bearer",
        desktop_server,
    }))
}

async fn capabilities(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
) -> Result<Json<CapabilitiesResponse>, auth::AuthError> {
    require_bearer(&headers, &state.pairing).await?;
    Ok(Json(CapabilitiesResponse {
        platform: host_platform(),
        desktop_server: state.desktop_server.status().await.status,
        app_discovery: true,
        app_launch: state.launch.support().status(),
        files: "read_only",
        terminal: state.terminal.support().status(),
        session_control: state.session_control.status(),
        display_mode: state.display.status().await.status,
        display_rotate: state.rotate.support().await.status(),
        secure_desktop_active: state.desktop_server.secure_desktop_active().await,
    }))
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct DesktopSessionRequest {
    mode: DesktopSessionMode,
    width: u16,
    height: u16,
}

#[derive(Debug, Deserialize, Serialize, Clone, Copy)]
#[serde(rename_all = "snake_case")]
enum DesktopSessionMode {
    PrimaryMirror,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct DesktopSessionResponse {
    status: &'static str,
    mode: DesktopSessionMode,
    source_width: u16,
    source_height: u16,
    stream_width: u16,
    stream_height: u16,
    expires_at: String,
}

fn valid_desktop_session_dimensions(width: u16, height: u16) -> bool {
    (200..=4096).contains(&width)
        && (200..=4096).contains(&height)
        && width < height
        && width.is_multiple_of(2)
        && height.is_multiple_of(2)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct DisplayModeRequest {
    mode: RequestedDisplayMode,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum RequestedDisplayMode {
    Phone,
    Mirror,
    Rotate,
}

async fn prepare_desktop_session(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    body: Bytes,
) -> Result<Json<DesktopSessionResponse>, DesktopSessionHttpError> {
    require_bearer(&headers, &state.pairing)
        .await
        .map_err(|_| DesktopSessionHttpError::Auth)?;
    let request: DesktopSessionRequest =
        serde_json::from_slice(&body).map_err(|_| DesktopSessionHttpError::InvalidRequest)?;
    if !valid_desktop_session_dimensions(request.width, request.height) {
        return Err(DesktopSessionHttpError::InvalidRequest);
    }
    let ready = state
        .desktop_server
        .prepare_primary_mirror(request.width, request.height)
        .await
        .map_err(DesktopSessionHttpError::DesktopServer)?;
    Ok(Json(DesktopSessionResponse {
        status: "ready",
        mode: request.mode,
        source_width: ready.source_width,
        source_height: ready.source_height,
        stream_width: ready.stream_width,
        stream_height: ready.stream_height,
        expires_at: ready.expires_at,
    }))
}

enum DesktopSessionHttpError {
    Auth,
    InvalidRequest,
    DesktopServer(DesktopSessionError),
}

impl IntoResponse for DesktopSessionHttpError {
    fn into_response(self) -> Response {
        match self {
            // This endpoint's public contract intentionally treats malformed
            // and invalid bearer credentials like a missing credential. Other
            // endpoints retain their historical auth mapping.
            Self::Auth => (
                StatusCode::UNAUTHORIZED,
                Json(ErrorResponse {
                    error: "invalid_token",
                    message: "A valid GNOMAD Host bearer token is required for this endpoint.",
                }),
            )
                .into_response(),
            Self::InvalidRequest => (
                StatusCode::BAD_REQUEST,
                Json(ErrorResponse {
                    error: "invalid_desktop_session",
                    message: "Expected primary_mirror with even portrait width and height from 200 through 4096.",
                }),
            )
                .into_response(),
            Self::DesktopServer(error) if error.is_conflict() => (
                StatusCode::CONFLICT,
                Json(ErrorResponse {
                    error: "desktop_session_unavailable",
                    message: "A desktop connection or unconsumed session request is active.",
                }),
            )
                .into_response(),
            Self::DesktopServer(DesktopSessionError::CaptureUnavailable) => (
                StatusCode::SERVICE_UNAVAILABLE,
                Json(ErrorResponse {
                    error: "desktop_capture_unavailable",
                    message: "Primary desktop capture is unavailable on this host session.",
                }),
            )
                .into_response(),
            Self::DesktopServer(DesktopSessionError::ActiveConnection | DesktopSessionError::PendingRequest) => unreachable!(),
        }
    }
}

async fn get_display_mode(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
) -> Result<Json<DisplayStatus>, DisplayHttpError> {
    require_bearer(&headers, &state.pairing)
        .await
        .map_err(DisplayHttpError::Auth)?;
    Ok(Json(display_status(&state).await))
}

/// GRD's status, except that a GNOMAD-owned primary rotation reports `rotate`.
async fn display_status(state: &AppState) -> DisplayStatus {
    if state.rotate.is_active() {
        return DisplayStatus {
            status: "supported",
            mode: "rotate",
            reason: None,
        };
    }
    state.display.status().await
}

async fn set_display_mode(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    body: Bytes,
) -> Result<Json<DisplayStatus>, DisplayHttpError> {
    require_bearer(&headers, &state.pairing)
        .await
        .map_err(DisplayHttpError::Auth)?;
    let request: DisplayModeRequest =
        serde_json::from_slice(&body).map_err(|_| DisplayHttpError::InvalidRequest)?;
    let result = match request.mode {
        RequestedDisplayMode::Phone => {
            // Extend and rotate are exclusive: put the monitor back first.
            state
                .rotate
                .restore()
                .await
                .map_err(DisplayHttpError::Rotate)?;
            state.display.enable_phone_mode().await
        }
        RequestedDisplayMode::Mirror => {
            state
                .rotate
                .restore()
                .await
                .map_err(DisplayHttpError::Rotate)?;
            state.display.restore().await
        }
        RequestedDisplayMode::Rotate => {
            // Rotation only makes sense while GRD mirrors the primary.
            let grd = state.display.status().await;
            if grd.status == "supported" && grd.mode == "phone" {
                state
                    .display
                    .restore()
                    .await
                    .map_err(DisplayHttpError::Display)?;
                if state.display.status().await.mode == "phone" {
                    return Err(DisplayHttpError::ExtendActive);
                }
            }
            state
                .rotate
                .rotate()
                .await
                .map_err(DisplayHttpError::Rotate)?;
            return Ok(Json(display_status(&state).await));
        }
    };
    if matches!(request.mode, RequestedDisplayMode::Phone) && result.is_ok() {
        let geometry = Arc::clone(&state.geometry);
        tokio::spawn(async move {
            geometry.fix_phone_display_geometry().await;
        });
    }
    result.map(Json).map_err(DisplayHttpError::Display)
}

enum DisplayHttpError {
    Auth(auth::AuthError),
    InvalidRequest,
    Display(DisplayError),
    Rotate(RotateError),
    ExtendActive,
}
impl IntoResponse for DisplayHttpError {
    fn into_response(self) -> Response {
        match self {
            Self::Auth(error) => error.into_response(),
            Self::InvalidRequest => (
                StatusCode::BAD_REQUEST,
                Json(ErrorResponse {
                    error: "invalid_display_mode",
                    message: "Expected mode phone, mirror, or rotate.",
                }),
            )
                .into_response(),
            Self::ExtendActive => (
                StatusCode::CONFLICT,
                Json(ErrorResponse {
                    error: "display_extend_active",
                    message: "GNOME Remote Desktop is set to extend; rotate needs mirror mode.",
                }),
            )
                .into_response(),
            Self::Rotate(error) => {
                let (status, error_code, message) = error.http_parts();
                tracing::warn!(%error, "primary rotation failed");
                (
                    StatusCode::from_u16(status).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR),
                    Json(ErrorResponse {
                        error: error_code,
                        message,
                    }),
                )
                    .into_response()
            }
            Self::Display(error) => {
                let (status, code, message) = match &error {
                    DisplayError::Unsupported(_) => (
                        StatusCode::SERVICE_UNAVAILABLE,
                        "display_unsupported",
                        "Phone display mode is unavailable on this host session.",
                    ),
                    DisplayError::ActiveClient => (
                        StatusCode::CONFLICT,
                        "display_client_connected",
                        "An RDP client is connected.",
                    ),
                    _ => (
                        StatusCode::INTERNAL_SERVER_ERROR,
                        "display_operation_failed",
                        "Could not change host display mode.",
                    ),
                };
                tracing::warn!(%error, "display mode operation failed");
                (
                    status,
                    Json(ErrorResponse {
                        error: code,
                        message,
                    }),
                )
                    .into_response()
            }
        }
    }
}

async fn create_terminal(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    Json(request): Json<CreateTerminalRequest>,
) -> Result<(StatusCode, Json<terminal::TerminalSession>), TerminalHttpError> {
    require_bearer(&headers, &state.pairing)
        .await
        .map_err(TerminalHttpError::Auth)?;
    let session = state
        .terminal
        .create(request.acknowledge_host_control)
        .await
        .map_err(TerminalHttpError::Terminal)?;
    Ok((StatusCode::CREATED, Json(session)))
}

async fn stream_terminal(
    State(state): State<Arc<AppState>>,
    Path(id): Path<String>,
    headers: HeaderMap,
    websocket: WebSocketUpgrade,
) -> Result<Response, TerminalHttpError> {
    require_bearer(&headers, &state.pairing)
        .await
        .map_err(TerminalHttpError::Auth)?;
    let id = id
        .parse()
        .map_err(|_| TerminalHttpError::Terminal(TerminalError::NotFound))?;
    state
        .terminal
        .attach(id)
        .await
        .map_err(TerminalHttpError::Terminal)?;
    let terminal = Arc::clone(&state.terminal);
    let failed_upgrade_terminal = Arc::clone(&terminal);
    let websocket = websocket.on_failed_upgrade(move |_| {
        tokio::spawn(async move {
            failed_upgrade_terminal.release(id).await;
        });
    });
    Ok(websocket.on_upgrade(move |socket| terminal.run(socket, id)))
}

async fn list_files(
    State(state): State<Arc<AppState>>,
    Query(query): Query<ListFilesQuery>,
    headers: HeaderMap,
) -> Result<Json<files::DirectoryListing>, FileHttpError> {
    require_bearer(&headers, &state.pairing)
        .await
        .map_err(FileHttpError::Auth)?;
    state
        .files
        .list(query.path.unwrap_or_default())
        .await
        .map(Json)
        .map_err(FileHttpError::Files)
}

async fn read_file(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    Json(request): Json<ReadFileRequest>,
) -> Result<Json<files::TextFile>, FileHttpError> {
    require_bearer(&headers, &state.pairing)
        .await
        .map_err(FileHttpError::Auth)?;
    state
        .files
        .read_text(request.path)
        .await
        .map(Json)
        .map_err(FileHttpError::Files)
}

async fn files_write_unsupported(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
) -> Result<Response, auth::AuthError> {
    require_bearer(&headers, &state.pairing).await?;
    Ok((
        StatusCode::NOT_IMPLEMENTED,
        Json(ErrorResponse {
            error: "file_write_unsupported",
            message: "GNOMAD Host file access is read-only in this release.",
        }),
    )
        .into_response())
}

async fn launch_app(
    State(state): State<Arc<AppState>>,
    Path(desktop_id): Path<String>,
    headers: HeaderMap,
) -> Result<Json<LaunchResponse>, LaunchHttpError> {
    require_bearer(&headers, &state.pairing)
        .await
        .map_err(LaunchHttpError::Auth)?;
    state
        .launch
        .launch(&desktop_id)
        .await
        .map_err(LaunchHttpError::Launch)?;
    Ok(Json(LaunchResponse {
        status: "launched",
        app_id: desktop_id,
    }))
}

async fn terminate_session(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
) -> Result<Response, auth::AuthError> {
    require_bearer(&headers, &state.pairing).await?;
    let reason = state.session_control.reason().to_string();
    tracing::warn!(%reason, "session termination requested but unsupported");
    Ok((
        StatusCode::SERVICE_UNAVAILABLE,
        Json(ErrorResponse {
            error: "session_terminate_unsupported",
            message: "Terminating the host session is not supported in this release.",
        }),
    )
        .into_response())
}

async fn apps(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
) -> Result<Json<Vec<DesktopApp>>, auth::AuthError> {
    require_bearer(&headers, &state.pairing).await?;
    Ok(Json(discover_apps(&state.app_dirs)))
}

#[derive(Debug)]
struct PairHttpError(PairingExchangeError);

impl From<PairingExchangeError> for PairHttpError {
    fn from(error: PairingExchangeError) -> Self {
        Self(error)
    }
}

impl IntoResponse for PairHttpError {
    fn into_response(self) -> Response {
        let (status, body) = match self.0 {
            PairingExchangeError::Invalid => (
                StatusCode::BAD_REQUEST,
                ErrorResponse {
                    error: "invalid_pairing_code",
                    message: "The pairing code is invalid or has already been used.",
                },
            ),
            PairingExchangeError::Expired => (
                StatusCode::GONE,
                ErrorResponse {
                    error: "expired_pairing_code",
                    message: "The pairing code has expired. Run `gnomad pair` again.",
                },
            ),
            PairingExchangeError::Storage(error) => {
                tracing::error!(%error, "could not persist paired-device token");
                (
                    StatusCode::INTERNAL_SERVER_ERROR,
                    ErrorResponse {
                        error: "pairing_storage_failed",
                        message: "GNOMAD Host could not save the paired-device token.",
                    },
                )
            }
        };
        (status, Json(body)).into_response()
    }
}

#[derive(Debug)]
enum LaunchHttpError {
    Auth(auth::AuthError),
    Launch(LaunchError),
}

#[derive(Debug)]
enum FileHttpError {
    Auth(auth::AuthError),
    Files(FileError),
}

impl IntoResponse for FileHttpError {
    fn into_response(self) -> Response {
        match self {
            Self::Auth(error) => error.into_response(),
            Self::Files(error) => {
                let (status, code, message) = match error {
                    FileError::InvalidPath => (
                        StatusCode::BAD_REQUEST,
                        "invalid_file_path",
                        "The requested file path is invalid.",
                    ),
                    FileError::Forbidden => (
                        StatusCode::FORBIDDEN,
                        "forbidden_file_path",
                        "The requested path is hidden or outside the allowed root.",
                    ),
                    FileError::NotFound => (
                        StatusCode::NOT_FOUND,
                        "file_not_found",
                        "The requested file or directory does not exist.",
                    ),
                    FileError::NotDirectory => (
                        StatusCode::CONFLICT,
                        "not_a_directory",
                        "The requested path is not a directory.",
                    ),
                    FileError::NotFile => (
                        StatusCode::CONFLICT,
                        "not_a_file",
                        "The requested path is not a regular file.",
                    ),
                    FileError::TooLarge => (
                        StatusCode::PAYLOAD_TOO_LARGE,
                        "file_too_large",
                        "The requested file exceeds the 1 MiB text-read limit.",
                    ),
                    FileError::NotText => (
                        StatusCode::UNSUPPORTED_MEDIA_TYPE,
                        "file_not_text",
                        "The requested file is not valid UTF-8 text.",
                    ),
                    FileError::Io(error) => {
                        tracing::error!(%error, "file API operation failed");
                        (
                            StatusCode::INTERNAL_SERVER_ERROR,
                            "file_operation_failed",
                            "GNOMAD Host could not complete the file operation.",
                        )
                    }
                };
                (
                    status,
                    Json(ErrorResponse {
                        error: code,
                        message,
                    }),
                )
                    .into_response()
            }
        }
    }
}

#[derive(Debug)]
enum TerminalHttpError {
    Auth(auth::AuthError),
    Terminal(TerminalError),
}

impl IntoResponse for TerminalHttpError {
    fn into_response(self) -> Response {
        match self {
            Self::Auth(error) => error.into_response(),
            Self::Terminal(error) => {
                let (status, code, message) = match error {
                    TerminalError::WarningRequired => (
                        StatusCode::BAD_REQUEST,
                        "terminal_warning_required",
                        "Acknowledge that terminal access controls the host shell.",
                    ),
                    TerminalError::Unsupported(reason) => {
                        tracing::warn!(%reason, "terminal is unsupported on this host");
                        (
                            StatusCode::SERVICE_UNAVAILABLE,
                            "terminal_unsupported",
                            "No supported host shell is available.",
                        )
                    }
                    TerminalError::Busy => (
                        StatusCode::CONFLICT,
                        "terminal_busy",
                        "A terminal session already exists.",
                    ),
                    TerminalError::NotFound => (
                        StatusCode::NOT_FOUND,
                        "terminal_not_found",
                        "The terminal session does not exist or expired.",
                    ),
                    TerminalError::AlreadyAttached => (
                        StatusCode::CONFLICT,
                        "terminal_already_attached",
                        "The terminal session is already attached.",
                    ),
                };
                (
                    status,
                    Json(ErrorResponse {
                        error: code,
                        message,
                    }),
                )
                    .into_response()
            }
        }
    }
}

impl IntoResponse for LaunchHttpError {
    fn into_response(self) -> Response {
        match self {
            Self::Auth(error) => error.into_response(),
            Self::Launch(LaunchError::NotFound) => (
                StatusCode::NOT_FOUND,
                Json(ErrorResponse {
                    error: "app_not_found",
                    message: "The requested application is not in the discovered allowlist.",
                }),
            )
                .into_response(),
            Self::Launch(LaunchError::NotLaunchable) => (
                StatusCode::CONFLICT,
                Json(ErrorResponse {
                    error: "app_not_launchable",
                    message: "The discovered application is not safely launchable.",
                }),
            )
                .into_response(),
            Self::Launch(LaunchError::Unsupported(reason)) => {
                tracing::warn!(%reason, "app launch is unsupported in the current host session");
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    Json(ErrorResponse {
                        error: "app_launch_unsupported",
                        message: "App launch is unavailable in the current host session.",
                    }),
                )
                    .into_response()
            }
            Self::Launch(LaunchError::Backend(error)) => {
                tracing::error!(%error, "gtk-launch failed");
                (
                    StatusCode::INTERNAL_SERVER_ERROR,
                    Json(ErrorResponse {
                        error: "app_launch_failed",
                        message: "GNOMAD Host could not launch the requested application.",
                    }),
                )
                    .into_response()
            }
        }
    }
}
