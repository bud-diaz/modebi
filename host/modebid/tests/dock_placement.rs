#![cfg(unix)]

use async_trait::async_trait;
use modebid::dock_placement::{
    DockPlacementBackend, DockPlacementDefaultOutcome, DockPlacementDefaultService,
    DockPlacementError,
};
use std::sync::{
    atomic::{AtomicUsize, Ordering},
    Arc, Mutex,
};

struct FakeBackend {
    visible: bool,
    enable_ok: bool,
    enable_calls: Arc<AtomicUsize>,
    is_visible_calls: Arc<AtomicUsize>,
    already_called: Mutex<bool>,
}
impl FakeBackend {
    fn new(
        visible: bool,
        enable_ok: bool,
        enable_calls: Arc<AtomicUsize>,
        is_visible_calls: Arc<AtomicUsize>,
    ) -> Self {
        Self {
            visible,
            enable_ok,
            enable_calls,
            is_visible_calls,
            already_called: Mutex::new(false),
        }
    }
}
#[async_trait]
impl DockPlacementBackend for FakeBackend {
    async fn is_visible(&self) -> bool {
        self.is_visible_calls.fetch_add(1, Ordering::SeqCst);
        self.visible
    }
    async fn enable(&self) -> Result<(), DockPlacementError> {
        // A single, explicit call budget -- catches a bug that would call
        // `enable` more than once for one `ensure_default_enabled` run.
        let mut already_called = self.already_called.lock().unwrap();
        assert!(!*already_called, "enable called more than once");
        *already_called = true;
        self.enable_calls.fetch_add(1, Ordering::SeqCst);
        if self.enable_ok {
            Ok(())
        } else {
            Err(DockPlacementError::Backend("boom".into()))
        }
    }
}

#[tokio::test]
async fn not_yet_visible_leaves_no_marker_and_never_calls_enable() {
    let temp = tempfile::tempdir().unwrap();
    let marker = temp.path().join("dock-placement-default-applied");
    let enable_calls = Arc::new(AtomicUsize::new(0));
    let is_visible_calls = Arc::new(AtomicUsize::new(0));
    let backend = FakeBackend::new(false, true, enable_calls.clone(), is_visible_calls.clone());
    let service = DockPlacementDefaultService::new(backend, marker.clone());

    let outcome = service.ensure_default_enabled().await.unwrap();

    assert_eq!(outcome, DockPlacementDefaultOutcome::NotYetVisible);
    assert!(!marker.exists());
    assert_eq!(enable_calls.load(Ordering::SeqCst), 0);
    assert_eq!(is_visible_calls.load(Ordering::SeqCst), 1);
}

#[tokio::test]
async fn visible_and_enable_succeeds_writes_marker() {
    let temp = tempfile::tempdir().unwrap();
    let marker = temp.path().join("nested/dock-placement-default-applied");
    let enable_calls = Arc::new(AtomicUsize::new(0));
    let is_visible_calls = Arc::new(AtomicUsize::new(0));
    let backend = FakeBackend::new(true, true, enable_calls.clone(), is_visible_calls.clone());
    let service = DockPlacementDefaultService::new(backend, marker.clone());

    let outcome = service.ensure_default_enabled().await.unwrap();

    assert_eq!(outcome, DockPlacementDefaultOutcome::Enabled);
    assert!(marker.exists());
    assert_eq!(enable_calls.load(Ordering::SeqCst), 1);
}

#[tokio::test]
async fn visible_but_enable_fails_still_writes_marker_so_it_never_retries() {
    let temp = tempfile::tempdir().unwrap();
    let marker = temp.path().join("dock-placement-default-applied");
    let enable_calls = Arc::new(AtomicUsize::new(0));
    let is_visible_calls = Arc::new(AtomicUsize::new(0));
    let backend = FakeBackend::new(true, false, enable_calls.clone(), is_visible_calls.clone());
    let service = DockPlacementDefaultService::new(backend, marker.clone());

    let outcome = service.ensure_default_enabled().await.unwrap();

    assert_eq!(outcome, DockPlacementDefaultOutcome::EnableFailed);
    assert!(marker.exists());
}

#[tokio::test]
async fn an_existing_marker_short_circuits_before_touching_the_backend_at_all() {
    let temp = tempfile::tempdir().unwrap();
    let marker = temp.path().join("dock-placement-default-applied");
    std::fs::write(&marker, b"").unwrap();
    let enable_calls = Arc::new(AtomicUsize::new(0));
    let is_visible_calls = Arc::new(AtomicUsize::new(0));
    // visible=true, enable_ok=true: would happily succeed if called, which
    // is exactly why the assertions below matter -- it must NOT be called.
    let backend = FakeBackend::new(true, true, enable_calls.clone(), is_visible_calls.clone());
    let service = DockPlacementDefaultService::new(backend, marker.clone());

    let outcome = service.ensure_default_enabled().await.unwrap();

    assert_eq!(outcome, DockPlacementDefaultOutcome::AlreadyHandled);
    assert_eq!(is_visible_calls.load(Ordering::SeqCst), 0);
    assert_eq!(enable_calls.load(Ordering::SeqCst), 0);
}
