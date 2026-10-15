"""Regression checks: historical build evidence must not imply device control proof."""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/validate_freerdp_spike.py"
DOC = ROOT / "docs/rdp-spike.md"
HISTORICAL = DOC.read_text().split("### 2026-10-14 — Reconciled physical-device proof")[0]

PROOF = """
### 2026-10-14 — Reconciled physical-device proof
Proof: signed_device_install=pass
Proof: nla_gfx_connect_redraw=pass
Proof: pointer_click=pass
Proof: keyboard_typing=pass
Proof: end_disconnect=pass
Proof: rotation=untested
Proof: reconnect=untested
"""


class SpikeEvidenceTests(unittest.TestCase):
    def run_checker(self, document):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "scripts/t640").mkdir(parents=True)
            (root / "docs").mkdir()
            (root / "scripts/validate_freerdp_spike.py").write_text(SCRIPT.read_text())
            (root / "scripts/t640/stage-freerdp-ios-spike-runbook.py").touch()
            (root / "docs/rdp-spike.md").write_text(document)
            return subprocess.run(
                [sys.executable, str(root / "scripts/validate_freerdp_spike.py")],
                capture_output=True, text=True, check=False,
            )

    def test_historical_build_and_not_proven_markers_do_not_claim_render_control(self):
        result = self.run_checker(HISTORICAL)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("render_control=not_proven", result.stdout)

    def test_complete_dated_proof_claims_control_but_not_rotation_or_reconnect(self):
        result = self.run_checker(HISTORICAL + PROOF)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("render_control=pass", result.stdout)
        self.assertIn("rotation=untested reconnect=untested", result.stdout)

    def test_missing_typing_marker_does_not_claim_control(self):
        result = self.run_checker(HISTORICAL + PROOF.replace("Proof: keyboard_typing=pass\n", ""))
        self.assertNotIn("render_control=pass", result.stdout)

    def test_missing_signed_install_does_not_claim_control(self):
        result = self.run_checker(HISTORICAL + PROOF.replace("Proof: signed_device_install=pass\n", ""))
        self.assertIn("signed_device_install=not_proven", result.stdout)
        self.assertIn("render_control=not_proven", result.stdout)

    def test_markers_outside_dated_section_do_not_claim_control(self):
        result = self.run_checker(HISTORICAL + PROOF.replace("### 2026-10-14 — Reconciled physical-device proof", "### Another section"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("render_control=not_proven", result.stdout)

    def test_conflicting_marker_fails_closed(self):
        conflict = PROOF.replace("Proof: pointer_click=pass", "Proof: pointer_click=not_proven\nProof: pointer_click=pass")
        result = self.run_checker(HISTORICAL + conflict)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("render_control=not_proven", result.stdout)

    def test_later_dated_section_supersedes_earlier_rotation_and_reconnect_markers(self):
        later_section = """
### 2026-10-15 — Rotation and reconnect proof
Proof: rotation=scaled_to_fit_verified
Proof: reconnect=background_foreground_verified
"""
        result = self.run_checker(HISTORICAL + PROOF + later_section)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("rotation=pass reconnect=pass", result.stdout)
        # The earlier section's render-control markers must still carry forward unchanged.
        self.assertIn("render_control=pass", result.stdout)

    def test_fenced_proof_markers_are_not_authoritative(self):
        result = self.run_checker(HISTORICAL + PROOF.replace("Proof: pointer_click=pass", "```text\nProof: pointer_click=pass\n```"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("render_control=not_proven", result.stdout)


if __name__ == "__main__":
    unittest.main()
