"""Source guardrails for the native in-session GNOMAD Node (device behavior needs a phone).

docs/gnomad-biometric-node-delta-spec.md section 7: a 54pt draggable Node that
snaps to all four edges/corners and opens six individual opaque icon controls.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BRIDGE = ROOT / 'apps/ios/GnomadLinuxApp/Sources/GnomadRDPBridge/GnomadFreeRDPDiagnosticSessionViewController.m'
MIRROR = ROOT / 'apps/ios/Gnomad/RDP/Bridge/GnomadFreeRDPDiagnosticSessionViewController.m'


def test_native_node_mirror_and_motion():
    native = BRIDGE.read_text()
    assert BRIDGE.read_bytes() == MIRROR.read_bytes()
    for token in ('kGnomadNodeDiameter = 54.0', 'gnomadSetNodeExpanded:',
                  'UIAccessibilityIsReduceMotionEnabled()', 'UISpringTimingParameters',
                  'UIImpactFeedbackGenerator', 'ui.node_position.portrait',
                  'ui.node_position.landscape', 'accessibilityPerformEscape'):
        assert token in native
    assert 'if (expanded && _gnomadUtilityPadVisible) [self gnomadSetUtilityPadVisible:NO];' in native


def test_native_node_icons_in_spec_order():
    native = BRIDGE.read_text()
    panel = native.split('- (void)gnomadInstallNodePanel', 1)[1].split('- (void)gnomadToggleNode:', 1)[0]
    titles = ['@"Desktop"', '@"Keyboard"', '@"Input mode"', '@"Display"', '@"Session"', '@"Disconnect"']
    positions = [panel.index(f'label:{t}') for t in titles]
    assert positions == sorted(positions)
    assert 'MBNodeCompute(' in panel
    assert 'UIScrollView' not in panel
    # Outside taps are swallowed by the transparent control and dismiss the icons.
    assert '_gnomadNodeCatcher = [[UIControl alloc]' in panel
    assert '@selector(gnomadCollapseNode:)' in panel
    assert 'UILongPressGestureRecognizer' in panel
    assert 'UIAccessibilityCustomAction' in panel
    assert '@"Utility keys"' in panel
    # Desktop sends a real Super key press (GNOME Activities overview).
    assert '[[RDPKeyboard getSharedRDPKeyboard] sendVirtualKeyCode:(VK_LWIN | KBDEXT)]' in native
    # Unsupported scaling policies are honestly disabled, not dead buttons.
    assert '[action setEnabled:NO];' in native
    # Disconnect is confirmed before the existing safe end-session path.
    assert '@"Disconnect from this desktop?"' in native


def test_native_flick_snaps_to_safe_edge_or_corner():
    native = BRIDGE.read_text()
    drag = native.split('- (void)gnomadControlBarPanned:', 1)[1].split('- (void)viewDidLoad', 1)[0]
    assert 'velocityInView:self.view' in drag
    assert '(velocity.x / 1000.0) * 0.998 / (1.0 - 0.998)' in drag
    assert 'gnomadClampedControlBarCenter:' in drag
    assert 'initialVelocity:' in drag
    assert 'gnomadPersistNodeCenter:target' in drag
    assert 'MBNodeCompute([self gnomadNodeSafeRect]' in drag
    assert 'MAX(insets.bottom, _gnomadKeyboardHeight)' in native
    assert 'kGnomadNodeEdgeClearance' in native


def test_native_negotiation_overlay_tracks_real_session_events():
    native = BRIDGE.read_text()
    assert '@"NEGOTIATING SESSION..."' in native
    connect = native.split('- (void)sessionDidConnect:', 1)[1].split('- (void)sessionBitmapContextWillChange:', 1)[0]
    assert '@"ADAPTING DESKTOP..."' in connect
    redraw = native.split('needsRedrawInRect:(CGRect)rect\n{', 1)[1].split('\n}\n', 1)[0]
    assert '_gnomadFirstFrameSeen' in redraw and 'gnomadDismissNegotiationOverlay' in redraw
    assert '[_connecting_view setHidden:YES];' in native
    assert 'Gnomad RDP connection failed' not in native
