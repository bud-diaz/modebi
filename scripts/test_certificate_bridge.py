"""Static certificate gate checks; not a replacement for an iOS/device handshake."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
NATIVE = ROOT / "apps/ios/Gnomad/RDP/Bridge"
CROSS = ROOT / "apps/ios/GnomadLinuxApp/Sources/GnomadRDPBridge"


class CertificateBridgeTests(unittest.TestCase):
    def test_mirrors_and_native_target(self):
        for name in ("ios_freerdp_ui.mm", "RDPSessionViewController.mm"):
            self.assertEqual((NATIVE / name).read_bytes(), (CROSS / name).read_bytes())
        project = (ROOT / "apps/ios/project.yml").read_text()
        self.assertIn("- ios_freerdp_ui.m", project)
        self.assertNotIn("- path: ../../../freerdp-ios-spike/FreeRDP-task02-bounded/client/iOS/Controllers/RDPSessionViewController.m\n", project)

    def test_verify_callbacks_fail_closed(self):
        for tree in (NATIVE, CROSS):
            source = (tree / "ios_freerdp_ui.mm").read_text()
            self.assertNotIn("security.accept_certificates", source)
            self.assertIn("[NSString stringWithUTF8String:fingerprint], @\"fingerprint\"", source)
            self.assertIn("old_fingerprint, flags, YES", source)
            self.assertIn("[NSNumber numberWithBool:NO] forKey:@\"result\"", source)
            self.assertIn("respondsToSelector:@selector(session:verifyCertificateWithParams:)", source)
            self.assertIn("[NSThread isMainThread]", source)
            self.assertIn("if ([[params objectForKey:@\"promptUnavailable\"] boolValue])", source)
            self.assertIn("dispatch_sync(dispatch_get_main_queue()", source)
            self.assertIn("while (![[params objectForKey:@\"completed\"] boolValue])", source)
            self.assertIn("(flags & VERIFY_CERT_FLAG_FP_IS_PEM)", source)
            self.assertNotIn("return 2;", source)

    def test_prompt_shows_change_and_requires_explicit_trust(self):
        for tree in (NATIVE, CROSS):
            source = (tree / "RDPSessionViewController.mm").read_text()
            self.assertIn('Previous fingerprint: %@\\nNew fingerprint: %@', source)
            self.assertIn('@"Refuse connection"', source)
            self.assertIn('style:UIAlertActionStyleCancel', source)
            self.assertIn('style:UIAlertActionStyleDestructive', source)
            self.assertIn('promptUnavailable', source)
            self.assertNotIn('[alert setPreferredAction:', source[source.index('- (void)session:(RDPSession *)session verifyCertificateWithParams:'):source.index('- (CGSize)sizeForFitScreenForSession:')])


if __name__ == "__main__":
    unittest.main()
