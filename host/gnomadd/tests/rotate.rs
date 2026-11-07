#![cfg(unix)]

use async_trait::async_trait;
use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
    Router,
};
use gnomadd::{
    display::{DisplayBackend, DisplayError, DisplayService, DisplaySupport},
    geometry::{GdctlResult, LogicalMonitor, LogicalMonitorRequest, PhysicalMonitor, Topology},
    pairing::{PairingManager, SystemClock},
    rotate::{RotateBackend, RotateError, RotateMode, RotateService, RotateSupport},
    router, AppState,
};
use std::{
    path::Path,
    sync::{Arc, Mutex},
    time::Duration,
};
use tower::ServiceExt;

/// A fake Mutter: `apply` with verify_only=false really changes `transforms`.
struct FakeRotate {
    transforms: Mutex<Vec<(String, u32)>>,
    primary_count: usize,
    clients: Mutex<bool>,
    verify_ok: bool,
    apply_ok: bool,
    calls: Mutex<Vec<(bool, String)>>,
}
impl FakeRotate {
    fn single() -> Self {
        Self {
            transforms: Mutex::new(vec![("HDMI-2".into(), 0)]),
            primary_count: 1,
            clients: Mutex::new(false),
            verify_ok: true,
            apply_ok: true,
            calls: Mutex::new(vec![]),
        }
    }
    fn transform(&self) -> u32 {
        self.transforms.lock().unwrap()[0].1
    }
    fn real_applies(&self) -> usize {
        self.calls
            .lock()
            .unwrap()
            .iter()
            .filter(|(v, _)| !v)
            .count()
    }
}
#[async_trait]
impl RotateBackend for FakeRotate {
    async fn support(&self) -> RotateSupport {
        RotateSupport::Supported
    }
    async fn topology(&self) -> Result<Topology, String> {
        let transforms = self.transforms.lock().unwrap().clone();
        Ok(Topology {
            monitors: transforms
                .iter()
                .map(|(c, _)| PhysicalMonitor {
                    connector: c.clone(),
                    current_mode: Some("3840x2160@30.000".into()),
                    current_pixels: Some((3840, 2160)),
                    supported_scales: vec![],
                })
                .collect(),
            logical_monitors: transforms
                .iter()
                .enumerate()
                .map(|(i, (c, t))| LogicalMonitor {
                    connectors: vec![c.clone()],
                    origin: (i as i32 * 1440, 0),
                    scale: 2.6666667461395264,
                    transform: *t,
                    primary: i < self.primary_count,
                })
                .collect(),
        })
    }
    async fn apply(
        &self,
        requests: &[LogicalMonitorRequest],
        verify_only: bool,
    ) -> Result<GdctlResult, String> {
        let transform = requests[0].transform;
        self.calls
            .lock()
            .unwrap()
            .push((verify_only, transform.to_string()));
        let ok = if verify_only {
            self.verify_ok
        } else {
            self.apply_ok
        };
        if ok && !verify_only {
            self.transforms.lock().unwrap()[0].1 = if transform == "90" { 1 } else { 0 };
        }
        Ok(GdctlResult {
            success: ok,
            stdout: String::new(),
            stderr: if ok { String::new() } else { "rejected".into() },
        })
    }
    async fn client_connected(&self) -> Result<bool, String> {
        Ok(*self.clients.lock().unwrap())
    }
}

fn service(dir: &Path, backend: Arc<FakeRotate>, mode: RotateMode) -> Arc<RotateService> {
    Arc::new(RotateService::new(
        backend,
        mode,
        dir.to_path_buf(),
        Duration::from_millis(10),
        Duration::from_millis(60),
    ))
}

#[tokio::test]
async fn rotate_verifies_then_applies_and_restore_puts_it_back() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeRotate::single());
    let rotate = service(temp.path(), backend.clone(), RotateMode::Apply);
    rotate.rotate().await.unwrap();
    assert_eq!(backend.transform(), 1);
    assert!(rotate.is_active());
    assert_eq!(
        *backend.calls.lock().unwrap(),
        vec![(true, "90".to_string()), (false, "90".to_string())]
    );
    let log = std::fs::read_to_string(temp.path().join("geometry-apply.log")).unwrap();
    assert!(!log.contains("--persistent"));
    rotate.restore().await.unwrap();
    assert_eq!(backend.transform(), 0);
    assert!(!rotate.is_active());
}

#[tokio::test]
async fn failed_verify_changes_nothing() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeRotate {
        verify_ok: false,
        ..FakeRotate::single()
    });
    let rotate = service(temp.path(), backend.clone(), RotateMode::Apply);
    assert!(matches!(
        rotate.rotate().await,
        Err(RotateError::VerifyFailed(_))
    ));
    assert_eq!(backend.real_applies(), 0);
    assert!(!rotate.is_active());
}

#[tokio::test]
async fn rejected_apply_leaves_no_restore_record() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeRotate {
        apply_ok: false,
        ..FakeRotate::single()
    });
    let rotate = service(temp.path(), backend.clone(), RotateMode::Apply);
    assert!(matches!(
        rotate.rotate().await,
        Err(RotateError::ApplyFailed(_))
    ));
    assert!(!rotate.is_active());
}

#[tokio::test]
async fn verify_only_never_applies() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeRotate::single());
    let rotate = service(temp.path(), backend.clone(), RotateMode::VerifyOnly);
    assert!(matches!(
        rotate.rotate().await,
        Err(RotateError::VerifyOnly)
    ));
    assert_eq!(backend.real_applies(), 0);
    assert!(!rotate.is_active());
}

#[tokio::test]
async fn off_mode_is_unsupported_without_probing() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeRotate::single());
    let rotate = service(temp.path(), backend.clone(), RotateMode::Off);
    assert_eq!(rotate.support().await.status(), "unsupported");
    assert!(matches!(
        rotate.rotate().await,
        Err(RotateError::Unsupported(_))
    ));
    assert!(backend.calls.lock().unwrap().is_empty());
}

#[tokio::test]
async fn refuses_multi_monitor_and_connected_client_without_gdctl_calls() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeRotate {
        transforms: Mutex::new(vec![("HDMI-1".into(), 0), ("DP-1".into(), 0)]),
        ..FakeRotate::single()
    });
    let rotate = service(temp.path(), backend.clone(), RotateMode::Apply);
    assert!(matches!(
        rotate.rotate().await,
        Err(RotateError::Refused(_))
    ));

    let backend = Arc::new(FakeRotate::single());
    *backend.clients.lock().unwrap() = true;
    let rotate = service(temp.path(), backend.clone(), RotateMode::Apply);
    assert!(matches!(
        rotate.rotate().await,
        Err(RotateError::ActiveClient)
    ));
    assert!(backend.calls.lock().unwrap().is_empty());
}

#[tokio::test]
async fn restore_keeps_a_rotation_the_user_changed() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeRotate::single());
    let rotate = service(temp.path(), backend.clone(), RotateMode::Apply);
    rotate.rotate().await.unwrap();
    backend.transforms.lock().unwrap()[0].1 = 3; // user picked 270 in Settings
    rotate.restore().await.unwrap();
    assert_eq!(backend.transform(), 3);
    assert!(!rotate.is_active());
    assert_eq!(backend.real_applies(), 1);
}

#[tokio::test]
async fn startup_recovery_restores_only_without_a_client() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeRotate::single());
    service(temp.path(), backend.clone(), RotateMode::Apply)
        .rotate()
        .await
        .unwrap();
    // A "restarted daemon" sees the record and a connected client: keep it.
    *backend.clients.lock().unwrap() = true;
    let restarted = Arc::new(RotateService::new(
        backend.clone(),
        RotateMode::Apply,
        temp.path().to_path_buf(),
        Duration::from_secs(60),
        Duration::from_secs(60),
    ));
    restarted.recover().await.unwrap();
    assert_eq!(backend.transform(), 1);
    *backend.clients.lock().unwrap() = false;
    restarted.recover().await.unwrap();
    assert_eq!(backend.transform(), 0);
    assert!(!restarted.is_active());
}

#[tokio::test]
async fn watchdog_restores_after_no_client_for_idle_timeout() {
    let temp = tempfile::tempdir().unwrap();
    let backend = Arc::new(FakeRotate::single());
    let rotate = service(temp.path(), backend.clone(), RotateMode::Apply);
    rotate.rotate().await.unwrap();
    *backend.clients.lock().unwrap() = true;
    tokio::time::sleep(Duration::from_millis(150)).await;
    assert_eq!(backend.transform(), 1, "kept while the phone is connected");
    *backend.clients.lock().unwrap() = false;
    for _ in 0..100 {
        if !rotate.is_active() {
            break;
        }
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    assert_eq!(backend.transform(), 0);
    assert!(!rotate.is_active());
}

#[tokio::test]
async fn corrupt_record_is_never_applied() {
    let temp = tempfile::tempdir().unwrap();
    std::fs::write(temp.path().join("rotate-restore.json"), "broken").unwrap();
    let backend = Arc::new(FakeRotate::single());
    let rotate = service(temp.path(), backend.clone(), RotateMode::Apply);
    assert!(matches!(
        rotate.restore().await,
        Err(RotateError::InvalidSavedValue)
    ));
    assert!(backend.calls.lock().unwrap().is_empty());
}

// --- HTTP ---

struct FakeGrd(Mutex<String>);
#[async_trait]
impl DisplayBackend for FakeGrd {
    async fn support(&self) -> DisplaySupport {
        DisplaySupport::Supported
    }
    async fn get_mode(&self) -> Result<String, DisplayError> {
        Ok(self.0.lock().unwrap().clone())
    }
    async fn set_mode(&self, value: &str) -> Result<(), DisplayError> {
        *self.0.lock().unwrap() = value.into();
        Ok(())
    }
    async fn restart(&self) -> Result<(), DisplayError> {
        Ok(())
    }
    async fn client_connected(&self) -> Result<bool, DisplayError> {
        Ok(false)
    }
    async fn get_dock_multi_monitor(&self) -> Result<Option<bool>, DisplayError> {
        Ok(None)
    }
    async fn set_dock_multi_monitor(&self, _: bool) -> Result<(), DisplayError> {
        Ok(())
    }
}

async fn app(root: &Path, grd: Arc<FakeGrd>, rotate: Arc<FakeRotate>) -> (Router, String) {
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
        grd,
        root.join("display-restore.json"),
    )));
    state.set_rotate_service(Arc::new(RotateService::new(
        rotate,
        RotateMode::Apply,
        root.join("state"),
        Duration::from_secs(60),
        Duration::from_secs(60),
    )));
    (router(Arc::new(state)), token)
}

fn post_mode(token: &str, mode: &str) -> Request<Body> {
    Request::builder()
        .method("POST")
        .uri("/v1/display/mode")
        .header("authorization", format!("Bearer {token}"))
        .header("content-type", "application/json")
        .body(Body::from(format!(r#"{{"mode":"{mode}"}}"#)))
        .unwrap()
}

fn get(token: &str, uri: &str) -> Request<Body> {
    Request::builder()
        .uri(uri)
        .header("authorization", format!("Bearer {token}"))
        .body(Body::empty())
        .unwrap()
}

async fn json(response: axum::response::Response) -> serde_json::Value {
    serde_json::from_slice(&to_bytes(response.into_body(), usize::MAX).await.unwrap()).unwrap()
}

#[tokio::test]
async fn http_rotate_then_mirror_round_trips_and_leaves_extend_off() {
    let temp = tempfile::tempdir().unwrap();
    let grd = Arc::new(FakeGrd(Mutex::new("extend".into())));
    let rotate = Arc::new(FakeRotate::single());
    // GNOMAD owns the extend setting, as after a previous Not-Desk session.
    std::fs::write(
        temp.path().join("display-restore.json"),
        r#"{"previous":"mirror-primary"}"#,
    )
    .unwrap();
    let (app, token) = app(temp.path(), grd.clone(), rotate.clone()).await;

    let caps = json(
        app.clone()
            .oneshot(get(&token, "/v1/capabilities"))
            .await
            .unwrap(),
    )
    .await;
    assert_eq!(caps["displayRotate"], "supported");

    let response = app
        .clone()
        .oneshot(post_mode(&token, "rotate"))
        .await
        .unwrap();
    assert_eq!(response.status(), StatusCode::OK);
    assert_eq!(json(response).await["mode"], "rotate");
    assert_eq!(*grd.0.lock().unwrap(), "mirror-primary");
    assert_eq!(rotate.transform(), 1);

    let status = json(
        app.clone()
            .oneshot(get(&token, "/v1/display/mode"))
            .await
            .unwrap(),
    )
    .await;
    assert_eq!(status["mode"], "rotate");

    let response = app
        .clone()
        .oneshot(post_mode(&token, "mirror"))
        .await
        .unwrap();
    assert_eq!(response.status(), StatusCode::OK);
    assert_eq!(json(response).await["mode"], "mirror");
    assert_eq!(rotate.transform(), 0);
}

#[tokio::test]
async fn http_phone_restores_rotation_before_extending() {
    let temp = tempfile::tempdir().unwrap();
    let grd = Arc::new(FakeGrd(Mutex::new("mirror-primary".into())));
    let rotate = Arc::new(FakeRotate::single());
    let (app, token) = app(temp.path(), grd.clone(), rotate.clone()).await;
    app.clone()
        .oneshot(post_mode(&token, "rotate"))
        .await
        .unwrap();
    assert_eq!(rotate.transform(), 1);
    let response = app
        .clone()
        .oneshot(post_mode(&token, "phone"))
        .await
        .unwrap();
    assert_eq!(json(response).await["mode"], "phone");
    assert_eq!(rotate.transform(), 0);
    assert_eq!(*grd.0.lock().unwrap(), "extend");
}

#[tokio::test]
async fn http_rotate_refusal_is_a_409_and_changes_nothing() {
    let temp = tempfile::tempdir().unwrap();
    let grd = Arc::new(FakeGrd(Mutex::new("mirror-primary".into())));
    let rotate = Arc::new(FakeRotate {
        transforms: Mutex::new(vec![("HDMI-1".into(), 0), ("DP-1".into(), 0)]),
        ..FakeRotate::single()
    });
    let (app, token) = app(temp.path(), grd, rotate.clone()).await;
    let response = app.oneshot(post_mode(&token, "rotate")).await.unwrap();
    assert_eq!(response.status(), StatusCode::CONFLICT);
    assert_eq!(json(response).await["error"], "rotate_refused");
    assert!(rotate.calls.lock().unwrap().is_empty());
}
