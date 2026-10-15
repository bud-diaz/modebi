use async_trait::async_trait;
use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
    Router,
};
use modebid::{
    launch::{LaunchBackend, LaunchBackendError, LaunchService, LaunchSupport},
    pairing::{PairingManager, SystemClock},
    router, AppState,
};
use std::{
    path::Path,
    sync::{Arc, Mutex},
};
use tower::ServiceExt;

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
    write_desktop_entry(temp.path(), "org.gnome.Nautilus.desktop", true);
    let backend = Arc::new(FakeBackend::supported());
    let (app, token) = authenticated_app(temp.path(), backend.clone()).await;

    let response = app
        .clone()
        .oneshot(launch_request("org.gnome.Nautilus.desktop", &token))
        .await
        .expect("launch response");
    assert_eq!(response.status(), StatusCode::OK);
    let body = to_bytes(response.into_body(), usize::MAX)
        .await
        .expect("launch body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("launch JSON");
    assert_eq!(json["status"], "launched");
    assert_eq!(json["appId"], "org.gnome.Nautilus.desktop");
    assert_eq!(
        *backend.launched.lock().expect("launch calls"),
        vec!["org.gnome.Nautilus.desktop"]
    );

    let unknown = app
        .clone()
        .oneshot(launch_request("org.gnome.Terminal.desktop", &token))
        .await
        .expect("unknown response");
    assert_eq!(unknown.status(), StatusCode::NOT_FOUND);
    assert_eq!(backend.launched.lock().expect("launch calls").len(), 1);

    let unauthorized = app
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/v1/apps/org.gnome.Nautilus.desktop/launch")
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
    write_desktop_entry(temp.path(), "--help.desktop", true);
    write_desktop_entry(temp.path(), "missing-exec.desktop", false);
    let backend = Arc::new(FakeBackend::supported());
    let (app, token) = authenticated_app(temp.path(), backend.clone()).await;

    let unsafe_response = app
        .clone()
        .oneshot(launch_request("--help.desktop", &token))
        .await
        .expect("unsafe response");
    assert_eq!(unsafe_response.status(), StatusCode::NOT_FOUND);

    let non_launchable = app
        .oneshot(launch_request("missing-exec.desktop", &token))
        .await
        .expect("non-launchable response");
    assert_eq!(non_launchable.status(), StatusCode::CONFLICT);
    assert!(backend.launched.lock().expect("launch calls").is_empty());
}

#[tokio::test]
async fn reports_runtime_support_and_backend_failures() {
    let temp = tempfile::tempdir().expect("tempdir");
    write_desktop_entry(temp.path(), "example.desktop", true);

    let unsupported_backend = Arc::new(FakeBackend::unsupported());
    let (unsupported_app, unsupported_token) =
        authenticated_app(temp.path(), unsupported_backend).await;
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
        .oneshot(launch_request("example.desktop", &unsupported_token))
        .await
        .expect("unsupported launch response");
    assert_eq!(unsupported_launch.status(), StatusCode::SERVICE_UNAVAILABLE);

    let failing_backend = Arc::new(FakeBackend::failing());
    let (failing_app, failing_token) = authenticated_app(temp.path(), failing_backend).await;
    let failed_launch = failing_app
        .oneshot(launch_request("example.desktop", &failing_token))
        .await
        .expect("failed launch response");
    assert_eq!(failed_launch.status(), StatusCode::INTERNAL_SERVER_ERROR);
}

async fn authenticated_app(app_dir: &Path, backend: Arc<FakeBackend>) -> (Router, String) {
    let pairing = Arc::new(
        PairingManager::new(
            app_dir.join("token.json"),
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
    let app_dirs = vec![app_dir.to_path_buf()];
    let launch = Arc::new(LaunchService::new(app_dirs.clone(), backend));
    (
        router(Arc::new(
            AppState::with_launch_service(pairing, app_dirs, launch, app_dir.to_path_buf())
                .expect("app state"),
        )),
        token,
    )
}

fn write_desktop_entry(directory: &Path, id: &str, has_exec: bool) {
    let exec = if has_exec { "Exec=example\n" } else { "" };
    std::fs::write(
        directory.join(id),
        format!("[Desktop Entry]\nType=Application\nName=Example\n{exec}"),
    )
    .expect("desktop fixture");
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
