//! Rust port of `GnomadBridgeClient` (apps/ios/GnomadCore/Sources/GnomadCore/Bridge).
//! Host-agnostic: every call takes `base_url`/`token` as parameters instead of
//! storing them, so one client works for any paired host.

use reqwest::StatusCode;
use serde::{de::DeserializeOwned, Deserialize, Serialize};
use uuid::Uuid;

#[derive(Debug, thiserror::Error, PartialEq, Eq, Clone)]
pub enum ApiError {
    #[error("unauthorized")]
    Unauthorized,
    #[error("server error: {error}: {message}")]
    Server { error: String, message: String },
    #[error("network error: {0}")]
    Network(String),
    #[error("decoding error: {0}")]
    Decoding(String),
}

#[derive(Debug, Deserialize)]
struct ErrorBody {
    error: String,
    message: String,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HealthResponse {
    pub status: String,
    pub service: String,
    pub version: String,
    pub auth_required: bool,
    #[serde(default = "default_platform")]
    pub platform: String,
    #[serde(default = "default_unsupported")]
    pub desktop_server: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct PairRequest {
    pub code: String,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PairResponse {
    pub token: String,
    pub token_type: String,
    #[serde(default)]
    pub desktop_server: Option<PairDesktopServerResponse>,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PairDesktopServerResponse {
    pub port: u16,
    pub username: String,
    pub password: String,
    pub cert_fingerprint: String,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CapabilitiesResponse {
    #[serde(default = "default_platform")]
    pub platform: String,
    #[serde(default = "default_unsupported")]
    pub desktop_server: String,
    pub app_discovery: bool,
    pub app_launch: String,
    pub files: String,
    pub terminal: String,
    pub session_control: String,
    #[serde(default = "default_unsupported")]
    pub display_mode: String,
    #[serde(default = "default_unsupported")]
    pub display_rotate: String,
    #[serde(default)]
    pub secure_desktop_active: bool,
}

fn default_platform() -> String {
    "linux".to_string()
}

fn default_unsupported() -> String {
    "unsupported".to_string()
}

#[derive(Debug, Clone, Copy, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum DisplayMode {
    Phone,
    Mirror,
    Rotate,
}

#[derive(Debug, Clone, Serialize)]
pub struct DisplayModeRequest {
    pub mode: DisplayMode,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct DisplayModeStatus {
    pub status: String,
    pub mode: String,
    pub reason: Option<String>,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum DesktopSessionMode {
    PrimaryMirror,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopSessionRequest {
    pub mode: DesktopSessionMode,
    pub width: u16,
    pub height: u16,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopSessionResponse {
    pub status: String,
    pub mode: DesktopSessionMode,
    pub source_width: u16,
    pub source_height: u16,
    pub stream_width: u16,
    pub stream_height: u16,
    pub expires_at: String,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopApp {
    pub id: String,
    pub name: String,
    pub generic_name: Option<String>,
    pub icon: Option<String>,
    pub categories: Vec<String>,
    pub launchable: bool,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LaunchResponse {
    pub status: String,
    pub app_id: String,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct FileEntry {
    pub name: String,
    pub path: String,
    pub kind: String,
    pub size: Option<u64>,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct DirectoryListing {
    pub path: String,
    pub entries: Vec<FileEntry>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ReadFileRequest {
    pub path: String,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct TextFile {
    pub path: String,
    pub content: String,
    pub size: u64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CreateTerminalRequest {
    pub acknowledge_host_control: bool,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TerminalSession {
    pub id: Uuid,
    pub stream_path: String,
}

#[derive(Clone, Default)]
pub struct ApiClient {
    http: reqwest::Client,
}

impl ApiClient {
    pub fn new() -> Self {
        Self {
            http: reqwest::Client::new(),
        }
    }

    fn url(base_url: &str, path: &str) -> String {
        format!("{}{path}", base_url.trim_end_matches('/'))
    }

    async fn handle<T: DeserializeOwned>(resp: reqwest::Response) -> Result<T, ApiError> {
        let status = resp.status();
        if status.is_success() {
            resp.json::<T>()
                .await
                .map_err(|e| ApiError::Decoding(e.to_string()))
        } else if status == StatusCode::UNAUTHORIZED || status == StatusCode::FORBIDDEN {
            Err(ApiError::Unauthorized)
        } else {
            match resp.json::<ErrorBody>().await {
                Ok(body) => Err(ApiError::Server {
                    error: body.error,
                    message: body.message,
                }),
                Err(_) => Err(ApiError::Server {
                    error: "unknown".to_string(),
                    message: format!("HTTP {status}"),
                }),
            }
        }
    }

    pub async fn health(&self, base_url: &str) -> Result<HealthResponse, ApiError> {
        let resp = self
            .http
            .get(Self::url(base_url, "/v1/health"))
            .send()
            .await
            .map_err(|e| ApiError::Network(e.to_string()))?;
        Self::handle(resp).await
    }

    pub async fn pair(&self, base_url: &str, code: &str) -> Result<PairResponse, ApiError> {
        let resp = self
            .http
            .post(Self::url(base_url, "/v1/pair"))
            .json(&PairRequest {
                code: code.to_string(),
            })
            .send()
            .await
            .map_err(|e| ApiError::Network(e.to_string()))?;
        Self::handle(resp).await
    }

    pub async fn capabilities(
        &self,
        base_url: &str,
        token: &str,
    ) -> Result<CapabilitiesResponse, ApiError> {
        let resp = self
            .http
            .get(Self::url(base_url, "/v1/capabilities"))
            .bearer_auth(token)
            .send()
            .await
            .map_err(|e| ApiError::Network(e.to_string()))?;
        Self::handle(resp).await
    }

    pub async fn display_mode(
        &self,
        base_url: &str,
        token: &str,
    ) -> Result<DisplayModeStatus, ApiError> {
        let resp = self
            .http
            .get(Self::url(base_url, "/v1/display/mode"))
            .bearer_auth(token)
            .send()
            .await
            .map_err(|e| ApiError::Network(e.to_string()))?;
        Self::handle(resp).await
    }

    pub async fn set_display_mode(
        &self,
        base_url: &str,
        token: &str,
        mode: DisplayMode,
    ) -> Result<DisplayModeStatus, ApiError> {
        let resp = self
            .http
            .post(Self::url(base_url, "/v1/display/mode"))
            .bearer_auth(token)
            .json(&DisplayModeRequest { mode })
            .send()
            .await
            .map_err(|e| ApiError::Network(e.to_string()))?;
        Self::handle(resp).await
    }

    pub async fn prepare_desktop_session(
        &self,
        base_url: &str,
        token: &str,
        width: u16,
        height: u16,
    ) -> Result<DesktopSessionResponse, ApiError> {
        let resp = self
            .http
            .post(Self::url(base_url, "/v1/desktop/session"))
            .bearer_auth(token)
            .json(&DesktopSessionRequest {
                mode: DesktopSessionMode::PrimaryMirror,
                width,
                height,
            })
            .send()
            .await
            .map_err(|e| ApiError::Network(e.to_string()))?;
        Self::handle(resp).await
    }

    pub async fn list_apps(&self, base_url: &str, token: &str) -> Result<Vec<DesktopApp>, ApiError> {
        let resp = self
            .http
            .get(Self::url(base_url, "/v1/apps"))
            .bearer_auth(token)
            .send()
            .await
            .map_err(|e| ApiError::Network(e.to_string()))?;
        Self::handle(resp).await
    }

    pub async fn launch_app(
        &self,
        base_url: &str,
        token: &str,
        id: &str,
    ) -> Result<LaunchResponse, ApiError> {
        let encoded = urlencoding_path_segment(id);
        let resp = self
            .http
            .post(Self::url(base_url, &format!("/v1/apps/{encoded}/launch")))
            .bearer_auth(token)
            .send()
            .await
            .map_err(|e| ApiError::Network(e.to_string()))?;
        Self::handle(resp).await
    }

    pub async fn list_files(
        &self,
        base_url: &str,
        token: &str,
        path: Option<&str>,
    ) -> Result<DirectoryListing, ApiError> {
        let mut request = self
            .http
            .get(Self::url(base_url, "/v1/files"))
            .bearer_auth(token);
        if let Some(path) = path {
            request = request.query(&[("path", path)]);
        }
        let resp = request
            .send()
            .await
            .map_err(|e| ApiError::Network(e.to_string()))?;
        Self::handle(resp).await
    }

    pub async fn read_file(
        &self,
        base_url: &str,
        token: &str,
        path: &str,
    ) -> Result<TextFile, ApiError> {
        let resp = self
            .http
            .post(Self::url(base_url, "/v1/files/read"))
            .bearer_auth(token)
            .json(&ReadFileRequest {
                path: path.to_string(),
            })
            .send()
            .await
            .map_err(|e| ApiError::Network(e.to_string()))?;
        Self::handle(resp).await
    }

    pub async fn create_terminal_session(
        &self,
        base_url: &str,
        token: &str,
        acknowledge_host_control: bool,
    ) -> Result<TerminalSession, ApiError> {
        let resp = self
            .http
            .post(Self::url(base_url, "/v1/terminal/sessions"))
            .bearer_auth(token)
            .json(&CreateTerminalRequest {
                acknowledge_host_control,
            })
            .send()
            .await
            .map_err(|e| ApiError::Network(e.to_string()))?;
        Self::handle(resp).await
    }
}

/// Percent-encode a single path segment (app id), mirroring
/// `.addingPercentEncoding(.urlPathAllowed)` on the iOS client.
fn urlencoding_path_segment(segment: &str) -> String {
    let mut out = String::with_capacity(segment.len());
    for byte in segment.bytes() {
        match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'~' => {
                out.push(byte as char)
            }
            _ => out.push_str(&format!("%{byte:02X}")),
        }
    }
    out
}
