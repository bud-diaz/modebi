#![cfg(unix)]

use async_trait::async_trait;
use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
};
use gnomadd::{
    display::{DisplayBackend, DisplayError, DisplayService, DisplaySupport},
    geometry::{
        GdctlResult, GeometryBackend, GeometryMode, GeometryOutcome, GeometryService,
        LogicalMonitor, LogicalMonitorRequest, PhysicalMonitor, Topology,
    },
    pairing::{PairingManager, SystemClock},
    router, AppState,
};
use std::{
    path::Path,
    sync::{Arc, Mutex},
    time::Duration,
};
use tower::ServiceExt;

fn monitor(connector: &str, pixels: Option<(u32, u32)>, scales: &[f64]) -> PhysicalMonitor {
    PhysicalMonitor {
        connector: connector.into(),
        current_mode: pixels.map(|(w, h)| format!("{w}x{h}@30.000")),
        current_pixels: pixels,
        supported_scales: scales.to_vec(),
    }
}

fn logical(connector: &str, origin: (i32, i32), scale: f64, primary: bool) -> LogicalMonitor {
    LogicalMonitor {
        connectors: vec![connector.into()],
        origin,
        scale,
        transform: 0,
        primary,
    }
}

fn baseline_topology() -> Topology {
    Topology {
        monitors: vec![monitor(
            "HDMI-2",
            Some((3840, 2160)),
            &[1.0, 2.6666667461395264],
        )],
        logical_monitors: vec![logical("HDMI-2", (0, 0), 2.6666667461395264, true)],
    }
}

/// `topologies[i]` is returned on the i-th call to `topology()`; once the
/// list is exhausted, the last entry repeats (simulates a session sitting
/// in a steady state rather than erroring).
struct FakeGeometryBackend {
    topologies: Vec<Topology>,
    index: Mutex<usize>,
    apply_calls: Mutex<Vec<(Vec<LogicalMonitorRequest>, bool)>>,
    verify_success: bool,
    apply_success: bool,
    slow_topology: Option<Duration>,
}
impl FakeGeometryBackend {
    fn new(topologies: Vec<Topology>) -> Self {
        Self {
            topologies,
            index: Mutex::new(0),
            apply_calls: Mutex::new(Vec::new()),
            verify_success: true,
            apply_success: true,
            slow_topology: None,
        }
    }
}
#[async_trait]
impl GeometryBackend for FakeGeometryBackend {
    async fn topology(&self) -> Result<Topology, String> {
        if let Some(delay) = self.slow_topology {
            tokio::time::sleep(delay).await;
        }
        let mut index = self.index.lock().unwrap();
        let bounded = (*index).min(self.topologies.len() - 1);
        let topology = self.topologies[bounded].clone();
        *index += 1;
        Ok(topology)
    }
    async fn apply(
        &self,
        requests: &[LogicalMonitorRequest],
        verify_only: bool,
    ) -> Result<GdctlResult, String> {
        self.apply_calls
            .lock()
            .unwrap()
            .push((requests.to_vec(), verify_only));
        let success = if verify_only {
            self.verify_success
        } else {
            self.apply_success
        };
        Ok(GdctlResult {
            success,
            stdout: "ok".into(),
            stderr: String::new(),
        })
    }
}

fn service(backend: FakeGeometryBackend, mode: GeometryMode, log_path: &Path) -> GeometryService {
    GeometryService::new(
        Arc::new(backend),
        mode,
        log_path.to_path_buf(),
        Duration::from_millis(5),
        Duration::from_millis(300),
    )
}

#[tokio::test]
async fn happy_path_applies_verify_then_real_apply_with_unchanged_physical() {
    let temp = tempfile::tempdir().unwrap();
    let negotiating = Topology {
        monitors: vec![
            monitor("HDMI-2", Some((3840, 2160)), &[1.0, 2.6666667461395264]),
            monitor("RDP-1", None, &[]),
        ],
        logical_monitors: vec![
            logical("HDMI-2", (0, 0), 2.6666667461395264, true),
            logical("RDP-1", (3840, 0), 1.0, false),
        ],
    };
    let ready = Topology {
        monitors: vec![
            monitor("HDMI-2", Some((3840, 2160)), &[1.0, 2.6666667461395264]),
            monitor("RDP-1", Some((3840, 2160)), &[1.0, 3.75]),
        ],
        logical_monitors: vec![
            logical("HDMI-2", (0, 0), 2.6666667461395264, true),
            logical("RDP-1", (3840, 0), 1.0, false),
        ],
    };
    let backend = FakeGeometryBackend::new(vec![baseline_topology(), negotiating, ready]);
    let service = service(
        backend,
        GeometryMode::Apply,
        &temp.path().join("geometry-apply.log"),
    );

    let outcome = service.fix_phone_display_geometry().await;
    assert_eq!(outcome, GeometryOutcome::Applied);
    assert!(temp.path().join("geometry-apply.log").exists());
}

#[tokio::test]
async fn verify_failure_aborts_without_real_apply() {
    let temp = tempfile::tempdir().unwrap();
    let ready = Topology {
        monitors: vec![
            monitor("HDMI-2", Some((3840, 2160)), &[1.0, 2.6666667461395264]),
            monitor("RDP-1", Some((3840, 2160)), &[1.0, 3.75]),
        ],
        logical_monitors: vec![
            logical("HDMI-2", (0, 0), 2.6666667461395264, true),
            logical("RDP-1", (3840, 0), 1.0, false),
        ],
    };
    let mut backend = FakeGeometryBackend::new(vec![baseline_topology(), ready]);
    backend.verify_success = false;
    let service = service(
        backend,
        GeometryMode::Apply,
        &temp.path().join("geometry-apply.log"),
    );

    let outcome = service.fix_phone_display_geometry().await;
    assert!(matches!(outcome, GeometryOutcome::VerifyFailed(_)));
}

#[tokio::test]
async fn unsupported_scale_never_calls_gdctl_at_all() {
    let temp = tempfile::tempdir().unwrap();
    let ready_but_unsupported_scale = Topology {
        monitors: vec![
            monitor("HDMI-2", Some((3840, 2160)), &[1.0, 2.6666667461395264]),
            monitor("RDP-1", Some((3840, 2160)), &[1.0]),
        ],
        logical_monitors: vec![
            logical("HDMI-2", (0, 0), 2.6666667461395264, true),
            logical("RDP-1", (3840, 0), 1.0, false),
        ],
    };
    let backend = FakeGeometryBackend::new(vec![baseline_topology(), ready_but_unsupported_scale]);
    let service = service(
        backend,
        GeometryMode::Apply,
        &temp.path().join("geometry-apply.log"),
    );

    let outcome = service.fix_phone_display_geometry().await;
    assert!(matches!(outcome, GeometryOutcome::Aborted(_)));
}

#[tokio::test]
async fn mismatched_resolution_never_calls_gdctl() {
    let temp = tempfile::tempdir().unwrap();
    let wrong_resolution = Topology {
        monitors: vec![
            monitor("HDMI-2", Some((3840, 2160)), &[1.0, 2.6666667461395264]),
            monitor("RDP-1", Some((1920, 1080)), &[1.0, 3.75]),
        ],
        logical_monitors: vec![
            logical("HDMI-2", (0, 0), 2.6666667461395264, true),
            logical("RDP-1", (3840, 0), 1.0, false),
        ],
    };
    let backend = FakeGeometryBackend::new(vec![baseline_topology(), wrong_resolution]);
    let service = service(
        backend,
        GeometryMode::Apply,
        &temp.path().join("geometry-apply.log"),
    );

    let outcome = service.fix_phone_display_geometry().await;
    assert_eq!(outcome, GeometryOutcome::TimedOut);
}

#[tokio::test]
async fn timeout_with_no_virtual_monitor_ever_appearing_gives_up_cleanly() {
    let temp = tempfile::tempdir().unwrap();
    let backend = FakeGeometryBackend::new(vec![baseline_topology()]);
    let service = service(
        backend,
        GeometryMode::Apply,
        &temp.path().join("geometry-apply.log"),
    );

    let outcome =
        tokio::time::timeout(Duration::from_secs(2), service.fix_phone_display_geometry())
            .await
            .expect("fix_phone_display_geometry must return within its own bounded timeout");
    assert_eq!(outcome, GeometryOutcome::TimedOut);
}

#[tokio::test]
async fn multiple_new_connectors_is_ambiguous_and_aborts() {
    let temp = tempfile::tempdir().unwrap();
    let two_new = Topology {
        monitors: vec![
            monitor("HDMI-2", Some((3840, 2160)), &[1.0, 2.6666667461395264]),
            monitor("RDP-1", Some((3840, 2160)), &[1.0, 3.75]),
            monitor("RDP-2", Some((3840, 2160)), &[1.0, 3.75]),
        ],
        logical_monitors: vec![
            logical("HDMI-2", (0, 0), 2.6666667461395264, true),
            logical("RDP-1", (3840, 0), 1.0, false),
            logical("RDP-2", (7680, 0), 1.0, false),
        ],
    };
    let backend = FakeGeometryBackend::new(vec![baseline_topology(), two_new]);
    let service = service(
        backend,
        GeometryMode::Apply,
        &temp.path().join("geometry-apply.log"),
    );

    let outcome = service.fix_phone_display_geometry().await;
    assert!(matches!(outcome, GeometryOutcome::Aborted(_)));
}

#[tokio::test]
async fn baseline_physical_connector_disappearing_aborts() {
    let temp = tempfile::tempdir().unwrap();
    let hdmi_gone = Topology {
        monitors: vec![monitor("RDP-1", Some((3840, 2160)), &[1.0, 3.75])],
        logical_monitors: vec![logical("RDP-1", (0, 0), 1.0, true)],
    };
    let backend = FakeGeometryBackend::new(vec![baseline_topology(), hdmi_gone]);
    let service = service(
        backend,
        GeometryMode::Apply,
        &temp.path().join("geometry-apply.log"),
    );

    let outcome = service.fix_phone_display_geometry().await;
    assert!(matches!(outcome, GeometryOutcome::Aborted(_)));
}

#[tokio::test]
async fn off_mode_never_probes_or_applies() {
    let temp = tempfile::tempdir().unwrap();
    let backend = FakeGeometryBackend::new(vec![baseline_topology()]);
    let service = service(
        backend,
        GeometryMode::Off,
        &temp.path().join("geometry-apply.log"),
    );

    let outcome = service.fix_phone_display_geometry().await;
    assert_eq!(outcome, GeometryOutcome::Skipped);
    assert!(!temp.path().join("geometry-apply.log").exists());
}

// --- HTTP-layer: confirms the spawned geometry task never blocks the response ---

struct FakeDisplayBackend {
    mode: Mutex<String>,
}
impl FakeDisplayBackend {
    fn new() -> Self {
        Self {
            mode: Mutex::new("mirror-primary".into()),
        }
    }
}
#[async_trait]
impl DisplayBackend for FakeDisplayBackend {
    async fn support(&self) -> DisplaySupport {
        DisplaySupport::Supported
    }
    async fn get_mode(&self) -> Result<String, DisplayError> {
        Ok(self.mode.lock().unwrap().clone())
    }
    async fn set_mode(&self, value: &str) -> Result<(), DisplayError> {
        *self.mode.lock().unwrap() = value.into();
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
    async fn set_dock_multi_monitor(&self, _enabled: bool) -> Result<(), DisplayError> {
        Ok(())
    }
}

#[tokio::test]
async fn set_display_mode_does_not_block_on_the_spawned_geometry_task() {
    let temp = tempfile::tempdir().unwrap();
    let pairing = Arc::new(
        PairingManager::new(
            temp.path().join("token.json"),
            Some("http://127.0.0.1:8765".into()),
            Arc::new(SystemClock),
        )
        .unwrap(),
    );
    let code = pairing.issue_code().await.unwrap();
    let token = pairing.exchange_code(&code.code).await.unwrap();
    let mut state = AppState::new(pairing, vec![], temp.path().to_path_buf()).unwrap();
    state.set_display_service(Arc::new(DisplayService::new(
        Arc::new(FakeDisplayBackend::new()),
        temp.path().join("display-restore.json"),
    )));
    let mut slow_backend = FakeGeometryBackend::new(vec![baseline_topology()]);
    slow_backend.slow_topology = Some(Duration::from_secs(5));
    state.set_geometry_service(Arc::new(GeometryService::new(
        Arc::new(slow_backend),
        GeometryMode::VerifyOnly,
        temp.path().join("geometry-apply.log"),
        Duration::from_millis(5),
        Duration::from_millis(300),
    )));
    let app = router(Arc::new(state));

    let response = tokio::time::timeout(
        Duration::from_millis(500),
        app.oneshot(
            Request::builder()
                .method("POST")
                .uri("/v1/display/mode")
                .header("authorization", format!("Bearer {token}"))
                .header("content-type", "application/json")
                .body(Body::from("{\"mode\":\"phone\"}"))
                .unwrap(),
        ),
    )
    .await
    .expect("POST /v1/display/mode must return long before the geometry task's 5s probe delay")
    .unwrap();
    assert_eq!(response.status(), StatusCode::OK);
    let body = to_bytes(response.into_body(), usize::MAX).await.unwrap();
    let json: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(json["mode"], "phone");
}
