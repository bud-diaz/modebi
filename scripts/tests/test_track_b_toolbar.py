"""Source guardrails for the native in-session GNOMAD Node (device behavior needs a phone).

docs/gnomad-redesign-spec.md sections 10.4 and 11: a 54pt draggable Node that
snaps to the nearest side edge, persists its position per orientation, and
expands into a six-row panel whose outside taps never reach the remote desktop.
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


def test_native_node_menu_rows_in_spec_order():
    native = BRIDGE.read_text()
    panel = native.split('- (void)modebiInstallNodePanel', 1)[1].split('- (CGFloat)modebiNodePanelWidth', 1)[0]
    titles = ['@"Desktop"', '@"Keyboard"', '@"Input Mode"', '@"Display"', '@"Session"', '@"Disconnect"']
    positions = [panel.index(f'title:{t}') for t in titles]
    assert positions == sorted(positions)
    # Outside taps are swallowed by the catcher and dismiss the menu.
    assert '_modebiNodeCatcher = [[UIControl alloc]' in panel
    assert '@selector(modebiCollapseNode:)' in panel
    # The utility key pad stays reachable from the Keyboard row.
    assert '@selector(modebiToggleUtilityPad:)' in panel
    # Desktop sends a real Super key press (GNOME Activities overview).
    assert '[[RDPKeyboard getSharedRDPKeyboard] sendVirtualKeyCode:(VK_LWIN | KBDEXT)]' in native
    # Unsupported scaling policies are honestly disabled, not dead buttons.
    assert '[action setEnabled:NO];' in native
    # Disconnect is confirmed before the existing safe end-session path.
    assert '@"Disconnect from this desktop?"' in native


def test_native_flick_snaps_to_side_edge_at_keyboard_safe_bounds():
    native = BRIDGE.read_text()
    drag = native.split('- (void)modebiControlBarPanned:', 1)[1].split('- (void)viewDidLoad', 1)[0]
    assert 'velocityInView:self.view' in drag
    assert '(velocity.x / 1000.0) * 0.998 / (1.0 - 0.998)' in drag
    assert 'modebiClampedControlBarCenter:' in drag
    assert 'initialVelocity:' in drag
    assert 'modebiPersistNodeCenter:target' in drag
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
