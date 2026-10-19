"""Guard the iOS presentation rebrand without changing install or saved-data identity."""
from pathlib import Path
import plistlib
import re

ROOT = Path(__file__).resolve().parents[2]
IOS = ROOT / "apps/ios"
UI = IOS / "ModebiUI/Sources/ModebiUI"
CORE = IOS / "ModebiCore/Sources/ModebiCore"


def source(path):
    return (IOS / path).read_text()


def test_device_names_are_gnomad_without_changing_bundle_identity():
    native = plistlib.loads((IOS / "Modebi/Info.plist").read_bytes())
    linux = plistlib.loads((IOS / "ModebiLinuxApp/Info-overrides.plist").read_bytes())
    config = source("ModebiLinuxApp/xtool.yml")
    project = source("project.yml")
    assert native["CFBundleDisplayName"] == "GNOMAD"
    assert linux["CFBundleDisplayName"] == "GNOMAD"
    assert "bundleID: systems.paperweight.modebi" in config
    assert "infoPath: Info-overrides.plist" in config
    assert "PRODUCT_BUNDLE_IDENTIFIER: systems.paperweight.modebi" in project
    assert native["CFBundleIdentifier"] == "$(PRODUCT_BUNDLE_IDENTIFIER)"
    assert "PRODUCT_NAME: Modebi" in project


def test_saved_state_keys_and_keychain_services_stay_unchanged():
    expected = {
        "ModebiUI/Sources/ModebiUI/App/ModebiAppState.swift": 'inputModeDefaultsKey = "modebi.inputMode"',
        "ModebiCore/Sources/ModebiCore/Services/HostProfileStore.swift": 'defaultsKey = "systems.paperweight.modebi.hostProfiles.v2"',
        "ModebiCore/Sources/ModebiCore/Services/KeychainCredentialStore.swift": 'service = "systems.paperweight.modebi.rdp"',
        "ModebiCore/Sources/ModebiCore/Services/CompanionTokenStore.swift": 'service = "systems.paperweight.modebi.companion"',
    }
    for path, key in expected.items():
        assert key in source(path), path


def test_ios_visible_copy_uses_gnomad_and_real_pair_command():
    paths = [
        "Features/Onboarding/OnboardingView.swift",
        "Features/Machines/MachinesScreen.swift",
        "Features/Machines/MachineListView.swift",
        "Features/Machines/AppGridView.swift",
        "Features/Activity/ActivityScreen.swift",
        "Features/Setup/SetupScreen.swift",
        "Features/Connection/ConnectingScreen.swift",
        "Features/Connection/ConnectionStageCopy.swift",
        "Features/Hosts/HostSetupView.swift",
        "Features/Hosts/PairHostView.swift",
        "Features/Files/FilesBrowserView.swift",
        "Components/StatusIllustration.swift",
    ]
    for path in paths:
        text = (UI / path).read_text()
        # Only quoted UI strings, not Swift symbols/comments/internal references.
        assert not re.search(r'"[^"\n]*\bModebi\b[^"\n]*"', text), path
    pair = (UI / "Features/Hosts/PairHostView.swift").read_text()
    assert "`gnomad pair`" in pair
    assert '"Pair GNOMAD Host"' in pair
    bridge = (CORE / "Bridge/ModebiBridgeError.swift").read_text()
    assert '"GNOMAD Host no longer recognizes this device. Pair again."' in bridge
    assert not re.search(r'"[^"\n]*\bModebi Host\b[^"\n]*"', bridge)
    root = (UI / "App/RootView.swift").read_text()
    assert '?? "GNOMAD RDP Spike"' in root
    for launcher in (
        IOS / "Modebi/RDP/ModebiFreeRDPSessionLauncher.swift",
        IOS / "ModebiLinuxApp/Sources/ModebiLinuxApp/ModebiFreeRDPSessionLauncher.swift",
    ):
        assert '"GNOMAD could not find a visible view controller to present the RDP session"' in launcher.read_text()
