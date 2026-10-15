#!/usr/bin/env python3
"""Focused filesystem tests for the pinned FreeRDP patch guard."""
import hashlib
import importlib.util
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).with_name("apply-freerdp-patch.py")
REVIEWED_PATCH = Path(__file__).parent / "freerdp-patches/0001-ios-integration.patch"

class BuildConcurrencyTests(unittest.TestCase):
    def test_nested_openssl_build_is_bounded(self):
        patch = REVIEWED_PATCH.read_text()
        self.assertIn("diff --git a/client/iOS/cmake/ExternalOpenSSL.cmake b/client/iOS/cmake/ExternalOpenSSL.cmake", patch)
        self.assertIn("-  BUILD_COMMAND ${CMAKE_COMMAND} -E env ${_ossl_env} make -j build_sw", patch)
        self.assertIn("+  BUILD_COMMAND ${CMAKE_COMMAND} -E env ${_ossl_env} make -j1 build_sw", patch)

    def test_runbook_refuses_unbounded_generated_openssl_script(self):
        runbook = subprocess.run(
            ["python3", str(Path(__file__).with_name("stage-freerdp-ios-spike-runbook.py"))],
            capture_output=True, text=True, check=True,
        ).stdout
        self.assertIn('make -j1 build_sw', runbook)
        self.assertIn('Refusing unbounded OpenSSL build', runbook)
        self.assertIn('--parallel 1', runbook)



def git(cwd, *args):
    return subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True).stdout.decode().strip()


class PatchGuardTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.repo = Path(self.temp.name) / "repo"
        self.repo.mkdir()
        git(self.repo, "init", "-q")
        git(self.repo, "config", "user.email", "test@example.invalid")
        git(self.repo, "config", "user.name", "Test")
        (self.repo / "client/iOS").mkdir(parents=True)
        self.file = self.repo / "client/iOS/example.m"
        self.file.write_text("old\n")
        git(self.repo, "add", ".")
        git(self.repo, "commit", "-qm", "base")
        self.sha = git(self.repo, "rev-parse", "HEAD")
        self.file.write_text("new\n")
        self.patch = Path(self.temp.name) / "change.patch"
        self.patch.write_bytes(subprocess.run(["git", "diff", "--binary"], cwd=self.repo, check=True, capture_output=True).stdout)
        self.digest = hashlib.sha256(self.patch.read_bytes()).hexdigest()
        git(self.repo, "checkout", "--", ".")
        spec = importlib.util.spec_from_file_location("guard", SCRIPT)
        self.guard = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.guard)

    def apply(self, sha=None, digest=None):
        self.guard.apply_patch(self.repo, self.patch, sha or self.sha, digest or self.digest, ["client/iOS/example.m"])

    def test_clean_pinned_checkout_applies_exact_patch(self):
        self.apply()
        self.assertEqual(self.file.read_text(), "new\n")
        self.assertEqual(git(self.repo, "diff", "--cached", "--name-only"), "client/iOS/example.m")

    def test_git_diff_format_settings_do_not_reject_identical_postimage(self):
        # Patch bytes are pinned; diff rendering is not (abbrev/hunk context).
        git(self.repo, "config", "core.abbrev", "12")
        git(self.repo, "config", "diff.context", "0")
        self.apply()
        self.assertEqual(self.file.read_text(), "new\n")

    def test_rejects_wrong_commit_before_writing(self):
        with self.assertRaisesRegex(ValueError, "SHA mismatch"):
            self.apply(sha="0" * 40)
        self.assertEqual(self.file.read_text(), "old\n")

    def test_rejects_dirty_or_untracked_checkout(self):
        (self.repo / "extra").write_text("untracked")
        with self.assertRaisesRegex(ValueError, "not clean"):
            self.apply()
        self.assertEqual(self.file.read_text(), "old\n")

    def test_rejects_tampered_patch(self):
        self.patch.write_bytes(self.patch.read_bytes() + b"\n")
        with self.assertRaisesRegex(ValueError, "patch SHA-256 mismatch"):
            self.apply()
        self.assertEqual(self.file.read_text(), "old\n")

    def test_rejects_incorrect_reviewed_postimage_blob(self):
        patch = self.patch.read_text()
        patch = re.sub(r"(index [0-9a-f]+\.\.)[0-9a-f]+", r"\g<1>0000000", patch, count=1)
        self.patch.write_text(patch)
        with self.assertRaisesRegex(ValueError, "postimage mismatch: blob identities"):
            self.apply(digest=hashlib.sha256(self.patch.read_bytes()).hexdigest())

    def test_rejects_unexpected_patch_paths(self):
        with self.assertRaisesRegex(ValueError, "patch paths mismatch"):
            self.guard.apply_patch(self.repo, self.patch, self.sha, self.digest, ["client/iOS/other.m"])
        self.assertEqual(self.file.read_text(), "old\n")

    def test_rejects_reapplication(self):
        self.apply()
        with self.assertRaisesRegex(ValueError, "not clean"):
            self.apply()


if __name__ == "__main__":
    unittest.main()
