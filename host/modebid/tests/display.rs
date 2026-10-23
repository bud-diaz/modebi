#![cfg(unix)]

use async_trait::async_trait;
use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
    Router,
};
use modebid::{
    display::{DisplayBackend, DisplayError, DisplayService, DisplaySupport},
    pairing::{PairingManager, SystemClock},
    router, AppState,
};
use std::{
    path::Path,
    sync::{Arc, Mutex},
};
use tower::ServiceExt;

struct FakeBackend {
    value: Mutex<String>,
    support: DisplaySupport,
    clients: Mutex<bool>,
    restarts: Mutex<usize>,
    dock_multi_monitor: Mutex<Option<bool>>,
}
impl FakeBackend {
    fn new(value: &str) -> Self {
        Self {
            value: Mutex::new(value.into()),
            support: DisplaySupport::Supported,
            clients: Mutex::new(false),
            restarts: Mutex::new(0),
            dock_multi_monitor: Mutex::new(Some(false)),
        }
    }
}
#[async_trait]
impl DisplayBackend for FakeBackend {
    async fn support(&self) -> DisplaySupport {
        self.support.clone()
    }
    async fn get_mode(&self) -> Result<String, DisplayError> {
        Ok(self.value.lock().unwrap().clone())
    }
    async fn set_mode(&self, value: &str) -> Result<(), DisplayError> {
        *self.value.lock().unwrap() = value.into();
        Ok(())
    }
    async fn restart(&self) -> Result<(), DisplayError> {
        *self.restarts.lock().unwrap() += 1;
        Ok(())
    }
    async fn client_connected(&self) -> Result<bool, DisplayError> {
        Ok(*self.clients.lock().unwrap())
    }
    async fn get_dock_multi_monitor(&self) -> Result<Option<bool>, DisplayError> {
        Ok(*self.dock_multi_monitor.lock().unwrap())
    }
    async fn set_dock_multi_monitor(&self, enabled: bool) -> Result<(), DisplayError> {
        *self.dock_multi_monitor.lock().unwrap() = Some(enabled);
        Ok(())
    }
}

#[tokio::test]
async fn phone_mode_enables_dock_on_all_monitors_and_restores_prior_value() {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("display-restore.json");
    let backend = Arc::new(FakeBackend::new("mirror-primary"));
    let service = DisplayService::new(backend.clone(), path.clone());
    service.enable_phone_mode().await.unwrap();
    assert_eq!(*backend.dock_multi_monitor.lock().unwrap(), Some(true));
    assert!(std::fs::read_to_string(&path)
        .unwrap()
        .contains("dock_multi_monitor"));
    service.restore().await.unwrap();
    assert_eq!(*backend.dock_multi_monitor.lock().unwrap(), Some(false));
}

#[tokio::test]
async fn enable_saves_original_and_restore_round_trips() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeBackend::new("mirror-primary"));
    let service = DisplayService::new(backend.clone(), temp.path().join("display-restore.json"));
    assert_eq!(service.enable_phone_mode().await.unwrap().mode, "phone");
    assert_eq!(*backend.value.lock().unwrap(), "extend");
    assert!(temp.path().join("display-restore.json").exists());
    service.restore().await.unwrap();
    assert_eq!(*backend.value.lock().unwrap(), "mirror-primary");
    assert!(!temp.path().join("display-restore.json").exists());
    assert_eq!(*backend.restarts.lock().unwrap(), 2);
}

#[tokio::test]
async fn unsupported_explains_reason_without_mutation() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeBackend {
        support: DisplaySupport::Unsupported("GRD inactive".into()),
        ..FakeBackend::new("mirror-primary")
    });
    let service = DisplayService::new(backend.clone(), temp.path().join("display-restore.json"));
    assert_eq!(
        service.status().await.reason.as_deref(),
        Some("GRD inactive")
    );
    assert!(matches!(
        service.enable_phone_mode().await,
        Err(DisplayError::Unsupported(_))
    ));
    assert_eq!(*backend.value.lock().unwrap(), "mirror-primary");
}

#[tokio::test]
async fn recovery_restores_only_when_no_client_connected() {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("display-restore.json");
    let backend = Arc::new(FakeBackend::new("mirror-primary"));
    DisplayService::new(backend.clone(), path.clone())
        .enable_phone_mode()
        .await
        .unwrap();
    *backend.clients.lock().unwrap() = true;
    DisplayService::new(backend.clone(), path.clone())
        .recover()
        .await
        .unwrap();
    assert_eq!(*backend.value.lock().unwrap(), "extend");
    *backend.clients.lock().unwrap() = false;
    DisplayService::new(backend.clone(), path.clone())
        .recover()
        .await
        .unwrap();
    assert_eq!(*backend.value.lock().unwrap(), "mirror-primary");
    assert!(!path.exists());
}

#[tokio::test]
async fn corrupt_restore_record_never_changes_host_setting() {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("display-restore.json");
    std::fs::write(&path, r#"{"previous":"malicious"}"#).unwrap();
    let backend = Arc::new(FakeBackend::new("extend"));
    let service = DisplayService::new(backend.clone(), path.clone());
    assert!(matches!(
        service.recover().await,
        Err(DisplayError::InvalidSavedValue)
    ));
    assert_eq!(*backend.value.lock().unwrap(), "extend");
    assert!(path.exists());
}

#[tokio::test]
async fn corrupt_record_blocks_enable_without_changing_setting() {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("display-restore.json");
    std::fs::write(&path, "broken").unwrap();
    let backend = Arc::new(FakeBackend::new("mirror-primary"));
    assert!(matches!(
        DisplayService::new(backend.clone(), path)
            .enable_phone_mode()
            .await,
        Err(DisplayError::InvalidSavedValue)
    ));
    assert_eq!(*backend.value.lock().unwrap(), "mirror-primary");
}

#[tokio::test]
async fn enabling_existing_extend_does_not_claim_ownership_of_the_setting() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeBackend::new("extend"));
    let service = DisplayService::new(backend.clone(), temp.path().join("display-restore.json"));
    assert_eq!(service.enable_phone_mode().await.unwrap().mode, "phone");
    assert!(!temp.path().join("display-restore.json").exists());
    assert_eq!(*backend.restarts.lock().unwrap(), 0);
}

#[tokio::test]
async fn enable_phone_mode_refuses_while_a_client_is_connected() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeBackend::new("mirror-primary"));
    *backend.clients.lock().unwrap() = true;
    let service = DisplayService::new(backend.clone(), temp.path().join("display-restore.json"));
    assert!(matches!(
        service.enable_phone_mode().await,
        Err(DisplayError::ActiveClient)
    ));
    assert_eq!(*backend.value.lock().unwrap(), "mirror-primary");
    assert_eq!(*backend.restarts.lock().unwrap(), 0);
    assert!(!temp.path().join("display-restore.json").exists());
}

#[tokio::test]
async fn already_enabled_dock_is_not_reset_on_restore() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeBackend::new("mirror-primary"));
    *backend.dock_multi_monitor.lock().unwrap() = Some(true);
    let service = DisplayService::new(backend.clone(), temp.path().join("display-restore.json"));
    service.enable_phone_mode().await.unwrap();
    service.restore().await.unwrap();
    assert_eq!(*backend.dock_multi_monitor.lock().unwrap(), Some(true));
}

#[tokio::test]
async fn missing_ubuntu_dock_is_ignored() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeBackend::new("mirror-primary"));
    *backend.dock_multi_monitor.lock().unwrap() = None;
    let service = DisplayService::new(backend.clone(), temp.path().join("display-restore.json"));
    service.enable_phone_mode().await.unwrap();
    service.restore().await.unwrap();
    assert_eq!(*backend.dock_multi_monitor.lock().unwrap(), None);
}

#[tokio::test]
async fn old_restore_record_never_resets_dock() {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("display-restore.json");
    std::fs::write(&path, r#"{"previous":"mirror-primary"}"#).unwrap();
    let backend = Arc::new(FakeBackend::new("extend"));
    *backend.dock_multi_monitor.lock().unwrap() = Some(true);
    DisplayService::new(backend.clone(), path)
        .restore()
        .await
        .unwrap();
    assert_eq!(*backend.dock_multi_monitor.lock().unwrap(), Some(true));
}

#[tokio::test]
async fn crash_recovery_restores_owned_dock_setting() {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("display-restore.json");
    let backend = Arc::new(FakeBackend::new("mirror-primary"));
    DisplayService::new(backend.clone(), path.clone())
        .enable_phone_mode()
        .await
        .unwrap();
    DisplayService::new(backend.clone(), path.clone())
        .recover()
        .await
        .unwrap();
    assert_eq!(*backend.dock_multi_monitor.lock().unwrap(), Some(false));
    assert!(!path.exists());
}

#[tokio::test]
async fn user_disabled_dock_during_session_is_not_overwritten() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeBackend::new("mirror-primary"));
    let service = DisplayService::new(backend.clone(), temp.path().join("display-restore.json"));
    service.enable_phone_mode().await.unwrap();
    *backend.dock_multi_monitor.lock().unwrap() = Some(false);
    service.restore().await.unwrap();
    assert_eq!(*backend.dock_multi_monitor.lock().unwrap(), Some(false));
}

#[tokio::test]
async fn routes_require_auth_and_report_capability() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeBackend::new("mirror-primary"));
    let (app, token) = app(temp.path(), backend.clone()).await;
    for body in ["{\"mode\":\"phone\"}", "not-json"] {
        let response = app
            .clone()
            .oneshot(request("POST", "/v1/display/mode", None, Some(body)))
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::UNAUTHORIZED);
    }
    for method in ["GET", "POST"] {
        let response = app
            .clone()
            .oneshot(request(
                method,
                "/v1/display/mode",
                None,
                Some("{\"mode\":\"phone\"}"),
            ))
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::UNAUTHORIZED);
    }
    assert_eq!(*backend.value.lock().unwrap(), "mirror-primary");
    let capability = json(
        app.clone()
            .oneshot(request("GET", "/v1/capabilities", Some(&token), None))
            .await
            .unwrap(),
    )
    .await;
    assert_eq!(capability["displayMode"], "supported");
    let response = app
        .clone()
        .oneshot(request(
            "POST",
            "/v1/display/mode",
            Some(&token),
            Some("{\"mode\":\"phone\"}"),
        ))
        .await
        .unwrap();
    assert_eq!(response.status(), StatusCode::OK);
    assert_eq!(json(response).await["mode"], "phone");
    let response = app
        .clone()
        .oneshot(request("GET", "/v1/display/mode", Some(&token), None))
        .await
        .unwrap();
    assert_eq!(json(response).await["mode"], "phone");
    let response = app
        .clone()
        .oneshot(request(
            "POST",
            "/v1/display/mode",
            Some(&token),
            Some("{\"mode\":\"invalid\"}"),
        ))
        .await
        .unwrap();
    assert_eq!(response.status(), StatusCode::BAD_REQUEST);
    let extra = app
        .clone()
        .oneshot(request(
            "POST",
            "/v1/display/mode",
            Some(&token),
            Some("{\"mode\":\"phone\",\"extra\":true}"),
        ))
        .await
        .unwrap();
    assert_eq!(extra.status(), StatusCode::BAD_REQUEST);
    let response = app
        .oneshot(request(
            "POST",
            "/v1/display/mode",
            Some(&token),
            Some("{\"mode\":\"mirror\"}"),
        ))
        .await
        .unwrap();
    assert_eq!(json(response).await["mode"], "mirror");
}

async fn app(root: &Path, backend: Arc<FakeBackend>) -> (Router, String) {
    let pairing = Arc::new(
        PairingManager::new(
            root.join("token.json"),
            Some("http://127.0.0.1:8765".into()),
            Arc::new(SystemClock),
        )
        .unwrap(),
    );
    let code = pairing.issue_code().await.unwrap();
    let token = pairing.exchange_code(&code.code).await.unwrap();
    let mut state = AppState::new(pairing, vec![], root.to_path_buf()).unwrap();
    state.set_display_service(Arc::new(DisplayService::new(
        backend,
        root.join("display-restore.json"),
    )));
    (router(Arc::new(state)), token)
}
fn request(method: &str, uri: &str, token: Option<&str>, body: Option<&str>) -> Request<Body> {
    let mut builder = Request::builder().method(method).uri(uri);
    if let Some(token) = token {
        builder = builder.header("authorization", format!("Bearer {token}"));
    }
    if body.is_some() {
        builder = builder.header("content-type", "application/json");
    }
    builder
        .body(Body::from(body.unwrap_or_default().to_string()))
        .unwrap()
}
async fn json(response: axum::response::Response) -> serde_json::Value {
    serde_json::from_slice(&to_bytes(response.into_body(), usize::MAX).await.unwrap()).unwrap()
}
