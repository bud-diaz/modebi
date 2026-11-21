"""Source-level guardrails for the iOS bridge (UIKit is not buildable on Linux)."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LINUX = ROOT / 'apps/ios/GnomadLinuxApp/Sources/GnomadRDPBridge'
NATIVE = ROOT / 'apps/ios/Gnomad/RDP/Bridge'


def test_display_channel_and_live_device_geometry():
    freerdp = (LINUX / 'ios_freerdp.mm').read_text()
    controller = (LINUX / 'RDPSessionViewController.mm').read_text()
    assert 'DISP_DVC_CHANNEL_NAME' in freerdp
    assert 'ios_send_monitor_layout' in freerdp
    assert 'FreeRDP_SupportDisplayControl' in freerdp
    assert 'viewWillTransitionToSize:' in controller
    assert 'nativeScale' in controller
    assert 'gnomadPhoneDisplayEnabled' in controller
    assert 'monitor-layout' in controller
    assert 'ios_send_monitor_layout' in (LINUX / 'ios_freerdp_events.mm').read_text()
    assert '1170' not in controller and '2532' not in controller


def test_native_bridge_mirrors_modified_sources():
    for name in ('RDPSessionViewController.mm', 'ios_freerdp_ui.mm',
                 'GnomadFreeRDPDiagnosticSessionViewController.m', 'GnomadFreeRDPLauncher.m',
                 'GnomadGlass.m'):
        assert (LINUX / name).read_bytes() == (NATIVE / name).read_bytes(), name


def test_transport_failure_does_not_claim_the_host_is_unreachable():
    controller = (LINUX / 'GnomadFreeRDPDiagnosticSessionViewController.m').read_text()
    start = controller.index('if (code == FREERDP_ERROR_CONNECT_TRANSPORT_FAILED)')
    end = controller.index('\n\t\t\treturn [NSString stringWithFormat:', start)
    transport_case = controller[start:end]
    assert "Couldn't reach the host" not in transport_case
    assert 'Remote Login' in transport_case
    assert '3389' in transport_case
    assert '3390' in transport_case
    assert 'firewall' in transport_case.lower()
    assert 'credentials' in transport_case.lower()


def test_named_touch_phase_values_shared_across_files():
    header = (LINUX / 'include/ios_freerdp.h').read_text()
    assert 'GnomadTouchPhaseBegin' in header
    assert 'GnomadTouchPhaseUpdate' in header
    assert 'GnomadTouchPhaseEnd' in header
    assert 'GnomadTouchPhaseCancel' in header

    view = (LINUX / 'RDPSessionView.mm').read_text()
    assert 'GnomadTouchPhaseBegin' in view
    assert 'GnomadTouchPhaseCancel' in view

    events = (LINUX / 'ios_freerdp_events.mm').read_text()
    assert 'GnomadTouchPhase' in events

    freerdp = (LINUX / 'ios_freerdp.mm').read_text()
    assert 'GnomadTouchPhaseBegin' in freerdp
    assert 'GnomadTouchPhaseCancel' in freerdp


def test_touch_cancel_is_distinct_from_end():
    freerdp = (LINUX / 'ios_freerdp.mm').read_text()
    # Cancel must route to TouchCancel, not reuse TouchEnd as a stand-in --
    # each named phase picks a distinct RdpeiClientContext callback.
    cancel_case = freerdp.index('case GnomadTouchPhaseCancel:')
    next_case_or_close = freerdp.index('\n\t}', cancel_case)
    cancel_body = freerdp[cancel_case:next_case_or_close]
    assert 'send = mfi->rdpei->TouchCancel;' in cancel_body

    end_case = freerdp.index('case GnomadTouchPhaseEnd:')
    end_body = freerdp[end_case:cancel_case]
    assert 'send = mfi->rdpei->TouchEnd;' in end_body

    view = (LINUX / 'RDPSessionView.mm').read_text()
    assert 'touchesCancelled' in view
    cancelled_body_start = view.index('touchesCancelled:')
    assert 'GnomadTouchPhaseCancel' in view[cancelled_body_start:cancelled_body_start + 200]


def test_rdpei_capability_reported_on_connect_and_disconnect():
    freerdp = (LINUX / 'ios_freerdp.mm').read_text()
    assert 'GetVersion' in freerdp
    assert 'GetFeatures' in freerdp
    assert '@"native"' in freerdp
    assert '@"unavailable"' in freerdp
    assert '@"fallback"' in freerdp
    assert 'setTouchTransportInfo:' in freerdp

    session_header = (LINUX / 'include/RDPSession.h').read_text()
    assert 'didUpdateTouchTransport' in session_header

    controller = (LINUX / 'RDPSessionViewController.mm').read_text()
    assert 'didUpdateTouchTransport' in controller
    assert 'GnomadTouchTransportStateNative' in controller
    assert 'GnomadTouchTransportStateFallback' in controller
    assert 'GnomadTouchTransportStateUnavailable' in controller


def _gnomad_apply_input_mode_gesture_configuration_body(controller: str) -> str:
    # The symbol appears twice: once as the forward declaration in the
    # private category, once as the real implementation -- find the latter.
    marker = '- (void)gnomadApplyInputModeGestureConfiguration\n{'
    config_start = controller.index(marker)
    config_end = controller.index('\n}', config_start)
    return controller[config_start:config_end]


def test_direct_touch_disables_every_competing_relative_pointer_recognizer():
    controller = (LINUX / 'RDPSessionViewController.mm').read_text()
    body = _gnomad_apply_input_mode_gesture_configuration_body(controller)
    for recognizer in (
        '_gnomadSingleTapRecognizer',
        '_gnomadLongPressRecognizer',
        '_gnomadMousePanRecognizer',
        '_gnomadDoubleLongPressRecognizer',
        '_gnomadSingle3FingersTapRecognizer',
    ):
        assert recognizer in body, f'{recognizer} must be gated by input mode'


def test_rdpei_forwarding_only_enabled_once_transport_is_confirmed_native():
    controller = (LINUX / 'RDPSessionViewController.mm').read_text()
    body = _gnomad_apply_input_mode_gesture_configuration_body(controller)
    assert 'setGnomadDirectTouchEnabled:' in body
    assert 'GnomadTouchTransportStateNative' in body


def test_phone_display_size_is_not_a_hardcoded_landscape_resolution():
    # docs/not-desk-portrait-presets.md: the old fixed 3840x2160 landscape
    # request must be fully gone from the phone-mode sizing path.
    controller = (LINUX / 'RDPSessionViewController.mm').read_text()
    assert '3840' not in controller
    assert '2160' not in controller


def test_phone_pixels_method_reuses_one_retained_request_not_the_live_view_size():
    # The requested portrait dimensions must be the source of truth for both
    # the initial fit-to-screen path and every later DISP monitor-layout
    # request -- never re-derived from the live view size or re-read from
    # the session's own (mutable, server-renegotiable) FreeRDP settings
    # after connect, so a rotation can't accidentally re-send a different
    # size than what the user chose in Setup.
    controller = (LINUX / 'RDPSessionViewController.mm').read_text()
    assert 'gnomadRequestedPhoneDisplaySize' in controller
    marker = '- (CGSize)gnomadPhonePixelsForViewSize:(CGSize)viewSize\n{'
    method_start = controller.index(marker)
    method_end = controller.index('\n}', method_start)
    body = controller[method_start:method_end]
    assert '_gnomadRequestedPhoneDisplaySize' in body


def test_phone_display_request_setter_validates_portrait_even_and_bounded():
    controller = (LINUX / 'RDPSessionViewController.mm').read_text()
    setter_start = controller.index('- (void)setGnomadRequestedPhoneDisplaySize:')
    setter_end = controller.index('\n}', setter_start)
    body = controller[setter_start:setter_end]
    assert '200' in body and '4096' in body
    assert '% 2' in body or '& ~1' in body or '%2' in body


def test_not_desk_sessions_lock_orientation_to_portrait():
    # The device must not rotate out of portrait while a Not-Desk (phone
    # display) session is active; ordinary Desktop RDP keeps the app's full
    # Info.plist-declared mask (portrait + both landscapes, no upside-down).
    controller = (LINUX / 'RDPSessionViewController.mm').read_text()
    assert 'shouldAutorotateToInterfaceOrientation:' not in controller
    marker = '- (UIInterfaceOrientationMask)supportedInterfaceOrientations\n{'
    start = controller.index(marker)
    end = controller.index('\n}', start)
    body = controller[start:end]
    assert '_gnomadPhoneDisplayEnabled' in body
    assert 'UIInterfaceOrientationMaskPortrait' in body
    assert 'UIInterfaceOrientationMaskAllButUpsideDown' in body


def test_launcher_no_longer_zeroes_requested_phone_display_dimensions():
    # The launcher used to zero FreeRDP_DesktopWidth/Height for phone mode
    # to force an adaptive fit-screen size; it must now pass the chosen
    # portrait preset's actual pixels through unmodified.
    launcher = (LINUX / 'GnomadFreeRDPLauncher.m').read_text()
    assert 'FreeRDP_DesktopWidth, 0' not in launcher
    assert 'FreeRDP_DesktopHeight, 0' not in launcher
    phone_block_start = launcher.index('if (phoneDisplay)')
    phone_block_end = launcher.index('\n\t}', phone_block_start)
    phone_block = launcher[phone_block_start:phone_block_end]
    assert 'setGnomadRequestedPhoneDisplaySize' in phone_block


def test_not_desk_requests_user_configurable_rdp_client_scale():
    # A client-side DISP/capability DPI hint, not the separate host-side
    # Mutter logical-monitor scale (host/gnomadd/src/geometry.rs, gated
    # behind its explicit opt-in and untouched by this). Must only apply for
    # phone_display_enabled sessions -- ordinary Desktop RDP keeps scale 100.
    # The percentage itself must come from the session's own configured
    # notdesk_scale_percent (NotDeskScale in GnomadCore), never a hardcoded
    # literal, so Setup's "Not-Desk scale" picker actually has an effect and
    # a later rotation can't re-send a different literal than the initial
    # connect.
    header = (LINUX / 'include/ios_freerdp.h').read_text()
    assert 'notdesk_scale_percent' in header

    freerdp = (LINUX / 'ios_freerdp.mm').read_text()

    pre_connect_start = freerdp.index('static BOOL ios_pre_connect')
    phone_block_start = freerdp.index('phone_display_enabled)', pre_connect_start)
    phone_block_end = freerdp.index('\n\t}', phone_block_start)
    pre_connect_phone_block = freerdp[phone_block_start:phone_block_end]
    assert 'FreeRDP_DesktopScaleFactor, 300' not in pre_connect_phone_block
    assert 'FreeRDP_DeviceScaleFactor, 300' not in pre_connect_phone_block
    assert 'FreeRDP_DesktopScaleFactor, scalePercent' in pre_connect_phone_block
    assert 'FreeRDP_DeviceScaleFactor, scalePercent' in pre_connect_phone_block
    assert 'notdesk_scale_percent' in pre_connect_phone_block

    layout_start = freerdp.index('BOOL ios_send_monitor_layout')
    layout_end = freerdp.index('\n}', layout_start)
    layout_body = freerdp[layout_start:layout_end]
    assert 'layout.DesktopScaleFactor = 300' not in layout_body
    assert 'layout.DeviceScaleFactor = 300' not in layout_body
    assert 'layout.DesktopScaleFactor = mfi->notdesk_scale_percent' in layout_body
    assert 'layout.DeviceScaleFactor = mfi->notdesk_scale_percent' in layout_body


def test_not_desk_scale_property_defaults_preserve_prior_unconditional_behavior():
    # Shipping this setting must not change any existing session's look
    # until a user deliberately picks something other than the default --
    # both the view controller ivar default and the launcher's static
    # fallback must still be 300, matching the literal this replaces.
    controller = (LINUX / 'RDPSessionViewController.mm').read_text()
    assert 'gnomadNotDeskScalePercent' in controller
    assert '_gnomadNotDeskScalePercent = 300' in controller

    launcher = (LINUX / 'GnomadFreeRDPLauncher.m').read_text()
    assert 'GnomadNextNotDeskScalePercent = 300' in launcher
    assert 'setGnomadNotDeskScalePercent:' in launcher
