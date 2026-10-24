use gnomadd::desktop_server::session_request::{
    Clock, ConsumeResult, PendingMirrorRequestStore, ReservationResult, SessionMirrorConfig,
};
use std::sync::{Arc, Mutex};
use std::time::{Instant, SystemTime};

#[derive(Debug)]
struct TestClock(Mutex<(SystemTime, Instant)>);

impl TestClock {
    fn new() -> Self {
        Self(Mutex::new((SystemTime::UNIX_EPOCH, Instant::now())))
    }
}

impl Clock for TestClock {
    fn now_system(&self) -> SystemTime {
        self.0.lock().expect("test clock lock").0
    }

    fn now_instant(&self) -> Instant {
        self.0.lock().expect("test clock lock").1
    }
}

fn config() -> SessionMirrorConfig {
    SessionMirrorConfig::new(1920, 1080, 720, 1560)
}

#[test]
fn authenticated_session_start_path_consumes_once_without_desktop_resize() {
    let clock = Arc::new(TestClock::new());
    let store = PendingMirrorRequestStore::new(clock);
    store.prepare(config()).expect("prepare request");
    assert_eq!(store.reserve_connection(), ReservationResult::Reserved);

    // `size()` runs before authentication and locks in whatever `updates()`
    // will later consume; TLS/CredSSP happens in between the two calls.
    assert_eq!(
        store.lock_pending_request_for_active_connection(),
        Some(config())
    );

    // The updates hook is reached after authentication for every client; unlike
    // request_initial_size, it has no desktop-resize capability precondition.
    assert_eq!(
        store.consume_on_authenticated_session_start(),
        ConsumeResult::Consumed(config())
    );
    assert_eq!(
        store.consume_on_authenticated_session_start(),
        ConsumeResult::NoPendingRequest,
        "repeated authenticated-session-start callbacks must not consume twice"
    );
}

#[test]
fn credential_rotation_between_size_and_updates_does_not_retract_a_locked_request() {
    let clock = Arc::new(TestClock::new());
    let store = PendingMirrorRequestStore::new(clock);
    store.prepare(config()).expect("prepare request");
    assert_eq!(store.reserve_connection(), ReservationResult::Reserved);

    // size() locks the request in before authentication...
    assert_eq!(
        store.lock_pending_request_for_active_connection(),
        Some(config())
    );
    // ...then credentials rotate mid-handshake, which only clears `pending`.
    store.clear_for_credential_rotation();

    // updates() must still see the value size() already reported upstream.
    assert_eq!(
        store.consume_on_authenticated_session_start(),
        ConsumeResult::Consumed(config())
    );
}
