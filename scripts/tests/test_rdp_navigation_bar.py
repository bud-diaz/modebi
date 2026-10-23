"""Regression guard: no translucent UIKit navigation bar over RDP pixels."""
from pathlib import Path


LAUNCHER = (
    Path(__file__).resolve().parents[2]
    / "apps/ios/GnomadLinuxApp/Sources/GnomadRDPBridge/GnomadFreeRDPLauncher.m"
)


def test_rdp_navigation_bar_hidden_before_modal_presentation():
    source = LAUNCHER.read_text()
    creation = source.index("initWithRootViewController:sessionViewController")
    presentation = source.index("presentViewController:navigationController", creation)
    hidden = source.find("[navigationController setNavigationBarHidden:YES", creation, presentation)
    assert hidden != -1, "RDP navigation bar must be hidden before presenting the modal"
