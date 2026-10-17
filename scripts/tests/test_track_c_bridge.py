"""Source-level guardrails for the iOS bridge (UIKit is not buildable on Linux)."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LINUX = ROOT / 'apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge'
NATIVE = ROOT / 'apps/ios/Modebi/RDP/Bridge'


def test_display_channel_and_live_device_geometry():
    freerdp = (LINUX / 'ios_freerdp.mm').read_text()
    controller = (LINUX / 'RDPSessionViewController.mm').read_text()
    assert 'DISP_DVC_CHANNEL_NAME' in freerdp
    assert 'ios_send_monitor_layout' in freerdp
    assert 'FreeRDP_SupportDisplayControl' in freerdp
    assert 'viewWillTransitionToSize:' in controller
    assert 'nativeScale' in controller
    assert 'modebiPhoneDisplayEnabled' in controller
    assert 'monitor-layout' in controller
    assert 'ios_send_monitor_layout' in (LINUX / 'ios_freerdp_events.mm').read_text()
    assert '1170' not in controller and '2532' not in controller


def test_native_bridge_mirrors_modified_sources():
    for name in ('RDPSessionViewController.mm', 'ios_freerdp_ui.mm',
                 'ModebiFreeRDPDiagnosticSessionViewController.m', 'ModebiFreeRDPLauncher.m'):
        assert (LINUX / name).read_bytes() == (NATIVE / name).read_bytes(), name
