use async_trait::async_trait;
use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
    Router,
};
use gnomadd::{
    apps::DesktopApp,
    launch::{LaunchBackend, LaunchBackendError, LaunchService, LaunchSupport},
    pairing::{PairingManager, SystemClock},
    router, AppState,
};
use std::{
    path::Path,
    sync::{Arc, Mutex},
};
use tower::ServiceExt;

#[cfg(unix)]
const APP_ID: &str = "org.gnome.Nautilus.desktop";
#[cfg(windows)]
const APP_ID: &str = "Microsoft.WindowsCalculator_8wekyb3d8bbwe!App";
#[cfg(unix)]
const OTHER_APP_ID: &str = "org.gnome.Terminal.desktop";
#[cfg(windows)]
const OTHER_APP_ID: &str = "Microsoft.WindowsNotepad_8wekyb3d8bbwe!App";
#[cfg(unix)]
const NON_LAUNCHABLE_ID: &str = "missing-exec.desktop";
#[cfg(windows)]
const NON_LAUNCHABLE_ID: &str = "Contoso.MissingExec_123!App";

struct FakeBackend {
    support: LaunchSupport,
    fail: bool,
    launched: Mutex<Vec<String>>,
}

impl FakeBackend {
    fn supported() -> Self {
        Self {
            support: LaunchSupport::Supported,
            fail: false,
            launched: Mutex::new(Vec::new()),
        }
    }

    fn unsupported() -> Self {
        Self {
            support: LaunchSupport::Unsupported("test session has no display".to_string()),
            fail: false,
            launched: Mutex::new(Vec::new()),
        }
    }

    fn failing() -> Self {
        Self {
            support: LaunchSupport::Supported,
            fail: true,
            launched: Mutex::new(Vec::new()),
        }
    }
}

#[async_trait]
impl LaunchBackend for FakeBackend {
    fn support(&self) -> LaunchSupport {
        self.support.clone()
    }

    async fn launch(&self, desktop_id: &str) -> Result<(), LaunchBackendError> {
        self.launched
            .lock()
            .expect("launch call lock")
            .push(desktop_id.to_string());
        if self.fail {
            Err(LaunchBackendError::Exited(Some(1)))
        } else {
            Ok(())
        }
    }
}

#[tokio::test]
async fn launches_only_an_exact_discovered_desktop_id() {
    let temp = tempfile::tempdir().expect("tempdir");
    let backend = Arc::new(FakeBackend::supported());
    let (app, token) = authenticated_app(
        temp.path(),
        backend.clone(),
        vec![desktop_app(APP_ID, true)],
    )
    .await;

    let response = app
        .clone()
        .oneshot(launch_request(APP_ID, &token))
        .await
        .expect("launch response");
    assert_eq!(response.status(), StatusCode::OK);
    let body = to_bytes(response.into_body(), usize::MAX)
        .await
        .expect("launch body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("launch JSON");
    assert_eq!(json["status"], "launched");
    assert_eq!(json["appId"], APP_ID);
    assert_eq!(
        *backend.launched.lock().expect("launch calls"),
        vec![APP_ID]
    );

    let unknown = app
        .clone()
        .oneshot(launch_request(OTHER_APP_ID, &token))
        .await
        .expect("unknown response");
    assert_eq!(unknown.status(), StatusCode::NOT_FOUND);
    assert_eq!(backend.launched.lock().expect("launch calls").len(), 1);

    let unauthorized = app
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/v1/apps/{APP_ID}/launch"))
                .body(Body::empty())
                .expect("unauthorized request"),
        )
        .await
        .expect("unauthorized response");
    assert_eq!(unauthorized.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn rejects_unsafe_and_non_launchable_discovered_entries() {
    let temp = tempfile::tempdir().expect("tempdir");
    let backend = Arc::new(FakeBackend::supported());
    let apps = vec![
        desktop_app("--help.desktop", true),
        desktop_app(NON_LAUNCHABLE_ID, false),
    ];
    let (app, token) = authenticated_app(temp.path(), backend.clone(), apps).await;

    let unsafe_response = app
        .clone()
        .oneshot(launch_request("--help.desktop", &token))
        .await
        .expect("unsafe response");
    assert_eq!(unsafe_response.status(), StatusCode::NOT_FOUND);

    let non_launchable = app
        .oneshot(launch_request(NON_LAUNCHABLE_ID, &token))
        .await
        .expect("non-launchable response");
    assert_eq!(non_launchable.status(), StatusCode::CONFLICT);
    assert!(backend.launched.lock().expect("launch calls").is_empty());
}

#[tokio::test]
async fn reports_runtime_support_and_backend_failures() {
    let temp = tempfile::tempdir().expect("tempdir");
    let apps = vec![desktop_app(APP_ID, true)];

    let unsupported_backend = Arc::new(FakeBackend::unsupported());
    let (unsupported_app, unsupported_token) =
        authenticated_app(temp.path(), unsupported_backend, apps.clone()).await;
    let capabilities = unsupported_app
        .clone()
        .oneshot(authenticated_get("/v1/capabilities", &unsupported_token))
        .await
        .expect("capabilities response");
    assert_eq!(capabilities.status(), StatusCode::OK);
    let body = to_bytes(capabilities.into_body(), usize::MAX)
        .await
        .expect("capabilities body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("capabilities JSON");
    assert_eq!(json["appLaunch"], "unsupported");

    let unsupported_launch = unsupported_app
        .oneshot(launch_request(APP_ID, &unsupported_token))
        .await
        .expect("unsupported launch response");
    assert_eq!(unsupported_launch.status(), StatusCode::SERVICE_UNAVAILABLE);

    let failing_backend = Arc::new(FakeBackend::failing());
    let (failing_app, failing_token) = authenticated_app(temp.path(), failing_backend, apps).await;
    let failed_launch = failing_app
        .oneshot(launch_request(APP_ID, &failing_token))
        .await
        .expect("failed launch response");
    assert_eq!(failed_launch.status(), StatusCode::INTERNAL_SERVER_ERROR);
}

async fn authenticated_app(
    root: &Path,
    backend: Arc<FakeBackend>,
    apps: Vec<DesktopApp>,
) -> (Router, String) {
    let pairing = Arc::new(
        PairingManager::new(
            root.join("token.json"),
            Some("http://127.0.0.1:8765".to_string()),
            Arc::new(SystemClock),
        )
        .expect("pairing manager"),
    );
    let code = pairing.issue_code().await.expect("pairing code");
    let token = pairing
        .exchange_code(&code.code)
        .await
        .expect("paired token");
    let launch = Arc::new(LaunchService::with_apps(apps, backend));
    (
        router(Arc::new(
            AppState::with_launch_service(pairing, vec![], launch, root.to_path_buf())
                .expect("app state"),
        )),
        token,
    )
}

fn desktop_app(id: &str, launchable: bool) -> DesktopApp {
    DesktopApp {
        id: id.to_string(),
        name: "Example".to_string(),
        generic_name: None,
        icon: None,
        categories: Vec::new(),
        launchable,
    }
}

fn launch_request(id: &str, token: &str) -> Request<Body> {
    Request::builder()
        .method("POST")
        .uri(format!("/v1/apps/{id}/launch"))
        .header("authorization", format!("Bearer {token}"))
        .body(Body::empty())
        .expect("launch request")
}

fn authenticated_get(uri: &str, token: &str) -> Request<Body> {
    Request::builder()
        .uri(uri)
        .header("authorization", format!("Bearer {token}"))
        .body(Body::empty())
        .expect("authenticated request")
}
