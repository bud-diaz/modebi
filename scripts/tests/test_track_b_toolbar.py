"""Source guardrails for the two iOS toolbar layers (device behavior needs a phone)."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BRIDGE = ROOT / 'apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/ModebiFreeRDPDiagnosticSessionViewController.m'
MIRROR = ROOT / 'apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPDiagnosticSessionViewController.m'
DESKTOP = ROOT / 'apps/ios/ModebiUI/Sources/ModebiUI/Features/Desktop/DesktopView.swift'


def test_native_toolbar_state_material_and_mirror():
    native = BRIDGE.read_text()
    assert BRIDGE.read_bytes() == MIRROR.read_bytes()
    for token in ('UIBlurEffectStyleSystemThinMaterialDark',
                  'modebiSetControlBarCollapsed:', 'UIAccessibilityIsReduceMotionEnabled()',
                  'UISpringTimingParameters', 'UIImpactFeedbackGenerator',
                  'ui.control_bar_collapsed'):
        assert token in native
    assert 'if (collapsed && _modebiUtilityPadVisible) [self modebiSetUtilityPadVisible:NO];' in native


def test_native_flick_docks_at_keyboard_safe_bottom():
    native = BRIDGE.read_text()
    drag = native.split('- (void)modebiControlBarPanned:', 1)[1].split('- (void)viewDidLoad', 1)[0]
    assert 'velocityInView:self.view' in drag
    assert '(velocity.x / 1000.0) * 0.998 / (1.0 - 0.998)' in drag
    assert 'modebiClampedControlBarCenter:' in drag
    assert 'initialVelocity:' in drag
    assert 'MAX(insets.bottom, _modebiKeyboardHeight)' in native
    assert 'modebiRelayoutControlBarForWidthChange' in native
    assert '_modebiControlBarAvailableWidth' in native
    assert '[_modebiControlBarRow setFrame:CGRectMake(0, 0, width, 52.0)]' in native


def test_swiftui_control_cluster_persists_and_respects_motion():
    desktop = DESKTOP.read_text()
    assert '@AppStorage("ui.control_bar_collapsed")' in desktop
    assert '@Environment(\\.accessibilityReduceMotion)' in desktop
    assert 'isControlClusterCollapsed.toggle()' in desktop
    assert 'predictedEndTranslation' in desktop
    assert 'KeyboardToolbar(' in desktop and 'DesktopToolbar(' in desktop
    assert 'completionCriteria: .logicallyComplete' in desktop
    assert 'UIImpactFeedbackGenerator(style: .light).impactOccurred()' in desktop
