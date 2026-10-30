"""Mirror checks for the toolbar keyboard-toggle/shortcut bridge; not a device proof."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
NATIVE = ROOT / "apps/ios/Gnomad/RDP/Bridge"
CROSS_SRC = ROOT / "apps/ios/GnomadLinuxApp/Sources/GnomadRDPBridge"
CROSS_INCLUDE = CROSS_SRC / "include"


class RDPControlBridgeTests(unittest.TestCase):
    def test_mirrors(self):
        for name in ("GnomadFreeRDPLauncher.m", "GnomadFreeRDPDiagnosticSessionViewController.m", "GnomadGlass.m"):
            self.assertEqual((NATIVE / name).read_bytes(), (CROSS_SRC / name).read_bytes())
        for name in ("GnomadFreeRDPLauncher.h", "GnomadFreeRDPDiagnosticSessionViewController.h", "GnomadGlass.h"):
            self.assertEqual((NATIVE / name).read_bytes(), (CROSS_INCLUDE / name).read_bytes())

    def test_launcher_exposes_keyboard_and_shortcut_entry_points(self):
        header = (NATIVE / "GnomadFreeRDPLauncher.h").read_text()
        self.assertIn("toggleKeyboardOnActiveSession", header)
        self.assertIn("sendShortcutOnActiveSession:", header)
        self.assertIn("GnomadRDPKeyboardShortcut", header)
        source = (NATIVE / "GnomadFreeRDPLauncher.m").read_text()
        self.assertIn("[[GnomadActiveSessions anyObject] gnomadToggleKeyboardFromToolbar]", source)
        self.assertIn("[[GnomadActiveSessions anyObject] gnomadSendShortcut:shortcut]", source)

    def test_diagnostic_controller_transports_shortcuts_via_rdpkeyboard(self):
        header = (NATIVE / "GnomadFreeRDPDiagnosticSessionViewController.h").read_text()
        self.assertIn("gnomadToggleKeyboardFromToolbar", header)
        self.assertIn("gnomadSendShortcut:", header)
        source = (NATIVE / "GnomadFreeRDPDiagnosticSessionViewController.m").read_text()
        self.assertIn('#import "RDPKeyboard.h"', source)
        self.assertIn("[RDPKeyboard getSharedRDPKeyboard]", source)
        self.assertIn("sendEscapeKeyStroke", source)
        self.assertIn("sendEnterKeyStroke", source)
        self.assertIn("sendVirtualKeyCode:VK_TAB", source)
        self.assertIn("toggleCtrlKey", source)
        self.assertIn("toggleAltKey", source)
        self.assertIn("VK_DELETE", source)


if __name__ == "__main__":
    unittest.main()
