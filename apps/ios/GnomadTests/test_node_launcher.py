"""Source-level contract for UIKit integration (Linux cannot execute UIKit)."""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
A = ROOT / 'Gnomad/RDP/Bridge/GnomadFreeRDPDiagnosticSessionViewController.m'
B = ROOT / 'GnomadLinuxApp/Sources/GnomadRDPBridge/GnomadFreeRDPDiagnosticSessionViewController.m'

class NodeLauncherTests(unittest.TestCase):
    def test_native_mirrors(self):
        self.assertEqual(A.read_bytes(), B.read_bytes())

    def test_primary_launcher_is_six_opaque_icons_not_text_panel(self):
        source = A.read_text()
        self.assertIn('MBNodeCompute(', source)
        self.assertIn('GnomadNodeGeometry.h', A.read_text())
        self.assertIn('setBackgroundColor:GnomadColor(0x191322, 1.0)', source)
        self.assertNotIn('gnomadNodeRowWithSymbol:', source)
        self.assertNotIn('_gnomadNodeScroll', source)
        self.assertNotIn('_gnomadNodeCloseButton', source)
        self.assertNotIn('#if 0 // Superseded text-row panel', source)
        for symbol in ('macwindow.on.rectangle', 'keyboard', 'hand.tap', 'display', 'info.circle', 'rectangle.portrait.and.arrow.right'):
            self.assertIn(symbol, source)

    def test_utility_accessibility_and_dismissal(self):
        source = A.read_text()
        for token in ('UILongPressGestureRecognizer', 'UIAccessibilityCustomAction', '@"Utility keys"',
                      'gnomadSetNodeExpanded:NO', 'UIAccessibilityIsReduceMotionEnabled()',
                      'sessionDidDisconnect:', 'viewDidLayoutSubviews', 'gnomadKeyboardWillChangeFrame:'):
            self.assertIn(token, source)

    def test_safe_area_and_viewport_changes_close_launcher(self):
        source = A.read_text()
        self.assertIn('_gnomadLastViewSize', source)
        self.assertIn('_gnomadLastSafeInsets', source)
        self.assertIn('UIEdgeInsetsEqualToEdgeInsets', source)

if __name__ == '__main__':
    unittest.main()
