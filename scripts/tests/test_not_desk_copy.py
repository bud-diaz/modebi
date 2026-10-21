"""Guard the visible Not-Desk copy without changing the display-mode protocol."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
UI = ROOT / "apps/ios/ModebiUI/Sources/ModebiUI/Features"


def test_machines_cta_uses_not_desk_copy_and_existing_pairing_gate():
    source = (UI / "Machines/MachinesScreen.swift").read_text()
    for copy in (
        'GnomadEyebrow("What Desk?")',
        'Text("NOT-DESK.")',
        'Text("Pair GNOMAD Host to create a dedicated Ubuntu display for your iPhone, plus access host apps, Terminal, and Files.")',
        'Button("Set up Not-Desk", action: action)',
        'appState.hostProfile != nil, !appState.companionCoordinator.isPaired',
        'isPresentingPairHost = true',
    ):
        assert copy in source
    assert 'PhoneDisplayCTA' not in source


def test_settings_copy_keeps_availability_and_persistence():
    source = (UI / "Setup/SetupScreen.swift").read_text()
    for copy in (
        'title: "Not-Desk"',
        '"Creates a dedicated Ubuntu display for this iPhone. Ending the session restores your original display setup."',
        '"Requires a paired GNOMAD Host with display support. Ordinary mirrored RDP remains available."',
        '"Unlocks host apps, terminal, files and Not-Desk."',
        'appState.phoneDisplayEnabled',
        'appState.setPhoneDisplayEnabled(enabled)',
        'appState.phoneDisplayAvailable',
        '.disabled(!appState.phoneDisplayAvailable)',
    ):
        assert copy in source
    assert 'title: "Phone display"' not in source
