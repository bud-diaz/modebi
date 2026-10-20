"""Mirror checks for the toolbar keyboard-toggle/shortcut bridge; not a device proof."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
NATIVE = ROOT / "apps/ios/Modebi/RDP/Bridge"
CROSS_SRC = ROOT / "apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge"
CROSS_INCLUDE = CROSS_SRC / "include"


class RDPControlBridgeTests(unittest.TestCase):
    def test_mirrors(self):
        for name in ("ModebiFreeRDPLauncher.m", "ModebiFreeRDPDiagnosticSessionViewController.m", "ModebiGnomadGlass.m"):
            self.assertEqual((NATIVE / name).read_bytes(), (CROSS_SRC / name).read_bytes())
        for name in ("ModebiFreeRDPLauncher.h", "ModebiFreeRDPDiagnosticSessionViewController.h", "ModebiGnomadGlass.h"):
            self.assertEqual((NATIVE / name).read_bytes(), (CROSS_INCLUDE / name).read_bytes())

    def test_launcher_exposes_keyboard_and_shortcut_entry_points(self):
        header = (NATIVE / "ModebiFreeRDPLauncher.h").read_text()
        self.assertIn("toggleKeyboardOnActiveSession", header)
        self.assertIn("sendShortcutOnActiveSession:", header)
        self.assertIn("ModebiRDPKeyboardShortcut", header)
        source = (NATIVE / "ModebiFreeRDPLauncher.m").read_text()
        self.assertIn("[[ModebiActiveSessions anyObject] modebiToggleKeyboardFromToolbar]", source)
        self.assertIn("[[ModebiActiveSessions anyObject] modebiSendShortcut:shortcut]", source)

    def test_diagnostic_controller_transports_shortcuts_via_rdpkeyboard(self):
        header = (NATIVE / "ModebiFreeRDPDiagnosticSessionViewController.h").read_text()
        self.assertIn("modebiToggleKeyboardFromToolbar", header)
        self.assertIn("modebiSendShortcut:", header)
        source = (NATIVE / "ModebiFreeRDPDiagnosticSessionViewController.m").read_text()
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
