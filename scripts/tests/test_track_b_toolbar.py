"""Source guardrails for the native in-session GNOMAD Node (device behavior needs a phone).

docs/gnomad-biometric-node-delta-spec.md section 7: a 54pt draggable Node that
snaps to all four edges/corners and opens six individual opaque icon controls.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BRIDGE = ROOT / 'apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/ModebiFreeRDPDiagnosticSessionViewController.m'
MIRROR = ROOT / 'apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPDiagnosticSessionViewController.m'


def test_native_node_mirror_and_motion():
    native = BRIDGE.read_text()
    assert BRIDGE.read_bytes() == MIRROR.read_bytes()
    for token in ('kModebiNodeDiameter = 54.0', 'modebiSetNodeExpanded:',
                  'UIAccessibilityIsReduceMotionEnabled()', 'UISpringTimingParameters',
                  'UIImpactFeedbackGenerator', 'ui.node_position.portrait',
                  'ui.node_position.landscape', 'accessibilityPerformEscape'):
        assert token in native
    assert 'if (expanded && _modebiUtilityPadVisible) [self modebiSetUtilityPadVisible:NO];' in native


def test_native_node_icons_in_spec_order():
    native = BRIDGE.read_text()
    panel = native.split('- (void)modebiInstallNodePanel', 1)[1].split('- (void)modebiToggleNode:', 1)[0]
    titles = ['@"Desktop"', '@"Keyboard"', '@"Input mode"', '@"Display"', '@"Session"', '@"Disconnect"']
    positions = [panel.index(f'label:{t}') for t in titles]
    assert positions == sorted(positions)
    assert 'MBNodeCompute(' in panel
    assert 'UIScrollView' not in panel
    # Outside taps are swallowed by the transparent control and dismiss the icons.
    assert '_modebiNodeCatcher = [[UIControl alloc]' in panel
    assert '@selector(modebiCollapseNode:)' in panel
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
    drag = native.split('- (void)modebiControlBarPanned:', 1)[1].split('- (void)viewDidLoad', 1)[0]
    assert 'velocityInView:self.view' in drag
    assert '(velocity.x / 1000.0) * 0.998 / (1.0 - 0.998)' in drag
    assert 'modebiClampedControlBarCenter:' in drag
    assert 'initialVelocity:' in drag
    assert 'modebiPersistNodeCenter:target' in drag
    assert 'MBNodeCompute([self modebiNodeSafeRect]' in drag
    assert 'MAX(insets.bottom, _modebiKeyboardHeight)' in native
    assert 'kModebiNodeEdgeClearance' in native


def test_native_negotiation_overlay_tracks_real_session_events():
    native = BRIDGE.read_text()
    assert '@"NEGOTIATING SESSION..."' in native
    connect = native.split('- (void)sessionDidConnect:', 1)[1].split('- (void)sessionBitmapContextWillChange:', 1)[0]
    assert '@"ADAPTING DESKTOP..."' in connect
    redraw = native.split('needsRedrawInRect:(CGRect)rect\n{', 1)[1].split('\n}\n', 1)[0]
    assert '_modebiFirstFrameSeen' in redraw and 'modebiDismissNegotiationOverlay' in redraw
    assert '[_connecting_view setHidden:YES];' in native
    assert 'Modebi RDP connection failed' not in native
