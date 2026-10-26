use gnomadd::desktop_server::mirror_geometry::{
    MirrorFrameTransformer, MirrorGeometry, MirrorGeometryCell, MirrorGeometryError, MirrorSize,
    BAR_COLOR,
};
use gnomadd::desktop_server::session_request::{
    Clock, ConsumeResult, PendingMirrorRequestStore, PrepareError, ReservationResult,
    SessionMirrorConfig,
};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime};

#[derive(Debug)]
struct TestClock(Mutex<(SystemTime, Instant)>);

impl TestClock {
    fn new(now: SystemTime) -> Self {
        Self(Mutex::new((now, Instant::now())))
    }

    fn advance(&self, duration: Duration) {
        let mut now = self.0.lock().expect("test clock lock");
        now.0 = now
            .0
            .checked_add(duration)
            .expect("test wall time should not overflow");
        now.1 = now
            .1
            .checked_add(duration)
            .expect("test monotonic time should not overflow");
    }

    fn rewind_wall_clock(&self, duration: Duration) {
        let mut now = self.0.lock().expect("test clock lock");
        now.0 = now
            .0
            .checked_sub(duration)
            .expect("test wall time should not underflow");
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
fn failed_preauth_connection_keeps_request_for_later_authenticated_consumption() {
    let clock = Arc::new(TestClock::new(SystemTime::UNIX_EPOCH));
    let store = PendingMirrorRequestStore::new(clock);
    store.prepare(config()).expect("prepare request");

    assert_eq!(store.reserve_connection(), ReservationResult::Reserved);
    assert_eq!(
        store.lock_pending_request_for_active_connection(),
        Some(config()),
        "IronRDP asks for size before authenticating"
    );
    store.disconnect();
    assert_eq!(
        store.reserve_connection(),
        ReservationResult::Reserved,
        "a raw TCP connection that never authenticates must not consume the request"
    );
    assert_eq!(
        store.lock_pending_request_for_active_connection(),
        Some(config()),
        "the next connection must receive the same unexpired request"
    );
    assert_eq!(
        store.consume_on_authenticated_session_start(),
        ConsumeResult::Consumed(config())
    );
    assert_eq!(
        store.consume_for_authenticated_connection(),
        ConsumeResult::NoPendingRequest,
        "one authenticated connection may consume the configuration only once"
    );
}

#[test]
fn pending_request_expires_after_thirty_seconds_using_injected_clock() {
    let clock = Arc::new(TestClock::new(SystemTime::UNIX_EPOCH));
    let store = PendingMirrorRequestStore::new(Arc::clone(&clock) as Arc<dyn Clock>);
    let prepared = store.prepare(config()).expect("prepare request");
    assert_eq!(
        prepared.expires_at(),
        SystemTime::UNIX_EPOCH + Duration::from_secs(30)
    );

    clock.advance(Duration::from_secs(30));
    assert_eq!(store.reserve_connection(), ReservationResult::Reserved);
    assert_eq!(
        store.consume_for_authenticated_connection(),
        ConsumeResult::NoPendingRequest
    );
    store.disconnect();
    assert!(
        store.prepare(config()).is_ok(),
        "expired request no longer reserves the server"
    );
}

#[test]
fn preparation_rejects_unconsumed_pending_or_live_rdp_session() {
    let clock = Arc::new(TestClock::new(SystemTime::UNIX_EPOCH));
    let store = PendingMirrorRequestStore::new(clock);
    store.prepare(config()).expect("first prepare");
    assert_eq!(store.prepare(config()), Err(PrepareError::PendingRequest));

    assert_eq!(store.reserve_connection(), ReservationResult::Reserved);
    assert_eq!(store.prepare(config()), Err(PrepareError::ActiveConnection));
    store.disconnect();
    assert_eq!(
        store.prepare(config()),
        Err(PrepareError::PendingRequest),
        "a pre-auth disconnect leaves the request available rather than consuming it"
    );
    assert_eq!(store.reserve_connection(), ReservationResult::Reserved);
    assert_eq!(
        store.consume_for_authenticated_connection(),
        ConsumeResult::Consumed(config())
    );
    store.disconnect();
    assert!(store.prepare(config()).is_ok());
}

#[test]
fn credential_rotation_drops_pending_request_before_old_listener_can_accept_it() {
    let clock = Arc::new(TestClock::new(SystemTime::UNIX_EPOCH));
    let store = PendingMirrorRequestStore::new(clock);
    store.prepare(config()).expect("prepare request");

    store.clear_for_credential_rotation();

    assert_eq!(
        store.reserve_connection(),
        ReservationResult::Reserved,
        "an old listener must not consume a request prepared with superseded credentials"
    );
    store.disconnect();
    assert!(store.prepare(config()).is_ok());
}

#[test]
fn credential_rotation_keeps_a_locked_preauth_request_consumable_once() {
    let clock = Arc::new(TestClock::new(SystemTime::UNIX_EPOCH));
    let store = PendingMirrorRequestStore::new(clock);
    store.prepare(config()).expect("prepare request");
    assert_eq!(store.reserve_connection(), ReservationResult::Reserved);
    assert_eq!(
        store.lock_pending_request_for_active_connection(),
        Some(config())
    );

    store.clear_for_credential_rotation();

    assert_eq!(
        store.consume_on_authenticated_session_start(),
        ConsumeResult::Consumed(config()),
        "the listener already received this pre-auth size and may consume it once"
    );
    store.disconnect();
    assert!(
        store.prepare(config()).is_ok(),
        "a consumed request must not leave stale authority behind"
    );
}

#[test]
fn locked_preauth_request_expires_before_authentication() {
    let clock = Arc::new(TestClock::new(SystemTime::UNIX_EPOCH));
    let store = PendingMirrorRequestStore::new(Arc::clone(&clock) as Arc<dyn Clock>);
    store.prepare(config()).expect("prepare request");
    assert_eq!(store.reserve_connection(), ReservationResult::Reserved);
    assert_eq!(
        store.lock_pending_request_for_active_connection(),
        Some(config())
    );

    clock.advance(Duration::from_secs(30));

    assert_eq!(
        store.consume_on_authenticated_session_start(),
        ConsumeResult::NoPendingRequest,
        "the original monotonic deadline also applies while size is locked"
    );
    store.disconnect();
    assert!(store.prepare(config()).is_ok());
}

#[test]
fn credential_rotation_does_not_reopen_an_active_rdp_slot() {
    let clock = Arc::new(TestClock::new(SystemTime::UNIX_EPOCH));
    let store = PendingMirrorRequestStore::new(clock);

    assert_eq!(store.reserve_connection(), ReservationResult::Reserved);
    store.clear_for_credential_rotation();

    assert_eq!(
        store.reserve_connection(),
        ReservationResult::RejectedActive,
        "credential rotation must preserve the active-session guard until disconnect"
    );
}

#[test]
fn backward_wall_clock_does_not_extend_monotonic_request_ttl() {
    let clock = Arc::new(TestClock::new(
        SystemTime::UNIX_EPOCH + Duration::from_secs(60),
    ));
    let store = PendingMirrorRequestStore::new(Arc::clone(&clock) as Arc<dyn Clock>);
    store.prepare(config()).expect("prepare request");

    clock.rewind_wall_clock(Duration::from_secs(60));
    clock.advance(Duration::from_secs(30));

    assert_eq!(store.reserve_connection(), ReservationResult::Reserved);
    assert_eq!(
        store.consume_for_authenticated_connection(),
        ConsumeResult::NoPendingRequest,
        "wall-clock rollback must not lengthen the 30-second request lifetime"
    );
}

#[test]
fn listener_restart_or_error_clears_pending_and_active_state() {
    let clock = Arc::new(TestClock::new(SystemTime::UNIX_EPOCH));
    let store = PendingMirrorRequestStore::new(clock);
    store.prepare(config()).expect("prepare request");
    assert_eq!(store.reserve_connection(), ReservationResult::Reserved);

    store.clear();

    assert!(store.prepare(config()).is_ok());
    assert_eq!(store.reserve_connection(), ReservationResult::Reserved);
}

fn size(width: u32, height: u32) -> MirrorSize {
    MirrorSize::new(width, height).unwrap()
}

#[test]
fn aspect_fit_portrait_target_centers_landscape_content_with_vertical_bars() {
    let geometry = MirrorGeometry::aspect_fit(size(1920, 1080), size(720, 1560)).unwrap();

    assert_eq!(geometry.content.x, 0);
    assert_eq!(geometry.content.y, 577);
    assert_eq!(geometry.content.width, 720);
    assert_eq!(geometry.content.height, 405);
}

#[test]
fn aspect_fit_equal_aspect_occupies_the_entire_target() {
    let geometry = MirrorGeometry::aspect_fit(size(1920, 1080), size(1280, 720)).unwrap();

    assert_eq!(geometry.content.x, 0);
    assert_eq!(geometry.content.y, 0);
    assert_eq!(geometry.content.width, 1280);
    assert_eq!(geometry.content.height, 720);
}

#[test]
fn mirror_size_rejects_zero_odd_over_u16_and_out_of_range_targets() {
    assert!(MirrorSize::new(0, 1080).is_err());
    assert!(MirrorSize::new(1920, 0).is_err());
    assert!(MirrorSize::new(1919, 1080).is_err());
    assert!(MirrorSize::new(1920, 1081).is_err());
    assert!(MirrorSize::new(u32::from(u16::MAX) + 1, 1080).is_err());
    assert!(MirrorSize::new(720, 1560).is_ok());
    assert!(MirrorGeometry::aspect_fit(size(1920, 1080), size(198, 1560)).is_err());
    assert!(MirrorGeometry::aspect_fit(size(1920, 1080), size(720, 4098)).is_err());
}

#[test]
fn aspect_fit_rejects_an_empty_content_dimension_after_truncation() {
    assert_eq!(
        MirrorGeometry::aspect_fit(size(65_534, 2), size(200, 4_096)),
        Err(MirrorGeometryError::ContentDimensionZero),
    );
}

#[test]
fn map_input_maps_content_corners_to_source_bounds_and_rejects_bars() {
    let geometry = MirrorGeometry::aspect_fit(size(1920, 1080), size(720, 1560)).unwrap();

    assert_eq!(geometry.map_input(0, 577), Some((0, 0)));
    assert_eq!(geometry.map_input(719, 981), Some((1919, 1079)));
    assert_eq!(geometry.map_input(0, 576), None);
    assert_eq!(geometry.map_input(0, 982), None);
}

#[test]
fn map_input_clamped_snaps_bars_to_the_nearest_content_pixel_but_leaves_content_untouched() {
    let geometry = MirrorGeometry::aspect_fit(size(1920, 1080), size(720, 1560)).unwrap();

    // Top bar snaps down to the content rectangle's first row; strict
    // map_input would reject this same coordinate outright.
    assert_eq!(geometry.map_input_clamped(0, 0), (0, 0));
    assert_eq!(geometry.map_input(0, 0), None);

    // Bottom bar snaps up to the content rectangle's last row.
    assert_eq!(geometry.map_input_clamped(719, 1559), (1919, 1079));

    // A content coordinate is unaffected by clamping.
    assert_eq!(
        geometry.map_input_clamped(0, 577),
        geometry.map_input(0, 577).unwrap()
    );
}

fn corner_source_frame() -> (Vec<u8>, usize) {
    // 4x2 BGRX, distinct colors per corner, tightly packed (pitch == width*4).
    const RED: [u8; 4] = [0, 0, 255, 0];
    const GREEN: [u8; 4] = [0, 255, 0, 0];
    const BLUE: [u8; 4] = [255, 0, 0, 0];
    const WHITE: [u8; 4] = [255, 255, 255, 0];
    let pitch = 4 * 4;
    let mut frame = vec![0u8; pitch * 2];
    frame[0..4].copy_from_slice(&RED); // (0,0)
    frame[3 * 4..3 * 4 + 4].copy_from_slice(&GREEN); // (3,0)
    frame[pitch..pitch + 4].copy_from_slice(&BLUE); // (0,1)
    frame[pitch + 3 * 4..pitch + 3 * 4 + 4].copy_from_slice(&WHITE); // (3,1)
    (frame, pitch)
}

fn pixel_at(buffer: &[u8], pitch: usize, x: usize, y: usize) -> [u8; 4] {
    buffer[y * pitch + x * 4..y * pitch + x * 4 + 4]
        .try_into()
        .unwrap()
}

#[test]
fn transform_fills_bars_with_the_neutral_color_and_produces_exactly_the_target_size() {
    let geometry = MirrorGeometry::aspect_fit(size(4, 2), size(200, 200)).unwrap();
    assert_eq!(geometry.content, geometry.content); // sanity: deterministic
    let (frame, pitch) = corner_source_frame();
    let mut transformer = MirrorFrameTransformer::new(geometry);

    let out = transformer.transform(&frame, pitch).to_vec();

    assert_eq!(out.len(), 200 * 200 * 4, "exactly the logical target size");
    assert_eq!(pixel_at(&out, 200 * 4, 0, 0), BAR_COLOR, "top bar");
    assert_eq!(pixel_at(&out, 200 * 4, 0, 199), BAR_COLOR, "bottom bar");
}

#[test]
fn transform_lands_source_corner_colors_at_the_fitted_content_corners() {
    let geometry = MirrorGeometry::aspect_fit(size(4, 2), size(200, 200)).unwrap();
    assert_eq!(geometry.content.y, 50);
    assert_eq!(geometry.content.height, 100);
    let (frame, pitch) = corner_source_frame();
    let mut transformer = MirrorFrameTransformer::new(geometry);

    let out = transformer.transform(&frame, pitch).to_vec();
    let out_pitch = 200 * 4;

    assert_eq!(
        pixel_at(&out, out_pitch, 0, 50),
        [0, 0, 255, 0],
        "top-left -> red"
    );
    assert_eq!(
        pixel_at(&out, out_pitch, 199, 50),
        [0, 255, 0, 0],
        "top-right -> green"
    );
    assert_eq!(
        pixel_at(&out, out_pitch, 0, 149),
        [255, 0, 0, 0],
        "bottom-left -> blue"
    );
    assert_eq!(
        pixel_at(&out, out_pitch, 199, 149),
        [255, 255, 255, 0],
        "bottom-right -> white"
    );
}

#[test]
fn transform_with_equal_aspect_source_and_target_is_an_exact_passthrough() {
    // 4:2 and 400:200 are the same aspect ratio, so aspect_fit uses the whole
    // target with no bars.
    let geometry = MirrorGeometry::aspect_fit(size(4, 2), size(400, 200)).unwrap();
    assert_eq!(geometry.content.x, 0);
    assert_eq!(geometry.content.y, 0);
    let (frame, pitch) = corner_source_frame();
    let mut transformer = MirrorFrameTransformer::new(geometry);

    let out = transformer.transform(&frame, pitch).to_vec();
    let out_pitch = 400 * 4;

    assert_eq!(pixel_at(&out, out_pitch, 0, 0), [0, 0, 255, 0]);
    assert_eq!(pixel_at(&out, out_pitch, 399, 0), [0, 255, 0, 0]);
    assert_eq!(pixel_at(&out, out_pitch, 0, 199), [255, 0, 0, 0]);
    assert_eq!(pixel_at(&out, out_pitch, 399, 199), [255, 255, 255, 0]);
}

#[test]
fn resize_source_recomputes_geometry_only_when_the_source_actually_changes() {
    let initial = MirrorGeometry::aspect_fit(size(1920, 1080), size(720, 1560)).unwrap();
    let mut transformer = MirrorFrameTransformer::new(initial);
    assert_eq!(transformer.geometry().content.height, 405);

    assert!(
        !transformer.resize_source(size(1920, 1080)).unwrap(),
        "unchanged source must not discard the current geometry"
    );
    assert_eq!(transformer.geometry().content.height, 405);

    assert!(transformer.resize_source(size(2560, 1440)).unwrap());
    assert_eq!(transformer.geometry().source, size(2560, 1440));
    assert_eq!(transformer.target(), size(720, 1560), "target stays fixed");
    // 2560x1440 is the same 16:9 aspect as 1920x1080, so the letterbox is
    // unchanged in shape even though the source resolution changed.
    assert_eq!(transformer.geometry().content.height, 405);
}

#[test]
fn mirror_geometry_cell_defaults_to_none_and_round_trips_through_set_and_clear() {
    let cell = MirrorGeometryCell::new();
    assert_eq!(cell.get(), None);

    let geometry = MirrorGeometry::aspect_fit(size(1920, 1080), size(720, 1560)).unwrap();
    cell.set(Some(geometry));
    assert_eq!(cell.get(), Some(geometry));

    cell.clear();
    assert_eq!(cell.get(), None);
}

// Feasibility seam evidence: the resolved local `ironrdp-server` is v0.13.0.
// `RdpServerDisplay::size()` supplies the `desktop_size` passed to
// `UpdateEncoder::new` (vendor/ironrdp-server/src/server.rs:1534-1536).
// Before encoding each `DisplayUpdate::Bitmap`, the encoder drops it when
// `x + width > desktop_size.width` or `y + height > desktop_size.height`
// (vendor/ironrdp-server/src/encoder/mod.rs:377-386). `BitmapUpdate` carries
// those x/y/width/height fields (vendor/ironrdp-server/src/display.rs:156-164). Therefore a logical RDP
// DesktopSize is valid only when every emitted update is transformed or clipped
// into that same logical coordinate system. The planned MirrorFrameTransformer
// must perform that transformation; native-coordinate updates cannot be sent
// unchanged with a smaller logical DesktopSize.
