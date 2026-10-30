"""Structural contract for the GNOMAD security/window/website delta."""
from pathlib import Path
import plistlib

ROOT = Path(__file__).resolve().parents[2]
IOS = ROOT / "apps/ios"
UI = IOS / "GnomadUI/Sources/GnomadUI"


def test_both_shipped_app_plists_describe_face_id():
    for path in (IOS / "Gnomad/Info.plist", IOS / "GnomadLinuxApp/Info-overrides.plist"):
        data = plistlib.loads(path.read_bytes())
        assert data["NSFaceIDUsageDescription"] == "Use Face ID to unlock GNOMAD and protect saved machine details."


def test_product_url_has_one_canonical_definition_used_by_pair_and_about():
    links = (UI / "Branding/GnomadLinks.swift").read_text()
    pair = (UI / "Features/Hosts/PairHostView.swift").read_text()
    about = (UI / "Features/Setup/SetupScreen.swift").read_text()
    assert 'URL(string: "https://www.paperweighthq.com/gnomad")!' in links
    assert "GnomadLinks.productPage" in pair
    assert "GnomadLinks.productPage" in about
    assert "CFBundleVersion" not in about


def test_settings_app_lock_is_security_preference_not_permission_switch():
    text = (UI / "Features/Setup/SetupScreen.swift").read_text()
    assert "privacy.settingTitle" in text
    assert "privacy.setAppLockEnabled" in text
    assert "UIApplication.openSettingsURLString" in text
    assert "Face ID data is evaluated by iOS" in text


def test_machine_windows_have_independent_maximize_and_minimize_actions():
    text = (UI / "Features/Machines/MachinesScreen.swift").read_text()
    assert 'maximize: .active(' in text
    assert 'minimize: machinesReveal == .expanded' in text
    assert 'minimize: appsReveal == .expanded' in text
    assert '"Expand Your Machines"' in text
    assert '"Minimize Your Machines"' in text
    # The apps window title is platform-aware, so its labels interpolate it.
    assert '"Expand \\(onDesktopWindowTitle(for: host))"' in text
    assert '"Minimize \\(onDesktopWindowTitle(for: host))"' in text
    assert '"On Windows Desktop"' in text
    assert '"On Ubuntu Desktop"' in text
