"""Guard the visible Not-Desk copy without changing the display-mode protocol."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
UI = ROOT / "apps/ios/GnomadUI/Sources/GnomadUI/Features"


def test_machines_cta_uses_not_desk_copy_and_existing_pairing_gate():
    source = (UI / "Machines/MachinesScreen.swift").read_text()
    for copy in (
        'GnomadEyebrow("NOT-DESK")',
        'Text("What desk?")',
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
        'hostPlatform == .windows ? "Not-Desk · Primary Mirror" : "Not-Desk"',
        '"Creates a dedicated Ubuntu display for this iPhone. Ending the session restores your original display setup."',
        "\"Mirrors your PC's primary screen at a phone-sized stream. Your monitor stays unchanged; this is not a separate Windows desktop.\"",
        '"Requires a paired GNOMAD Host with display support. Ordinary mirrored RDP remains available."',
        '"Unlocks host apps, terminal, files and Not-Desk."',
        'appState.phoneDisplayEnabled',
        'appState.setPhoneDisplayEnabled(enabled)',
        'appState.phoneDisplayAvailable',
        '.disabled(!appState.phoneDisplayAvailable)',
    ):
        assert copy in source
    assert 'title: "Phone display"' not in source
    # Windows primary mirror must never be described as a virtual/extended/
    # resized display -- it is a stream of the existing primary monitor.
    lowered = source.lower()
    for forbidden in ("virtual display", "extended display", "resized primary display"):
        assert forbidden not in lowered
