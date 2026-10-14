#!/usr/bin/env python3
"""Apply the reviewed iOS patch to a fresh, pinned FreeRDP checkout only."""
from __future__ import annotations

import argparse
import hashlib
from pathlib import Path
import subprocess
import sys

UPSTREAM_SHA = "d66f15c331fa0e9c9a343bbb1930a71e6ff3d9b3"
PATCH_SHA256 = "d6297ac4639e5b7bf7ee823a9ed2d40171803ae1f579ca72a6273839afffd2ac"
PATCH = Path(__file__).parent / "freerdp-patches/0001-ios-integration.patch"
PATHS = [
    "client/iOS/Additions/TSXAdditions.m",
    "client/iOS/Controllers/BookmarkListController.m",
    "client/iOS/Controllers/RDPSessionViewController.m",
    "client/iOS/FreeRDP/ios_freerdp.m",
    "client/iOS/Misc/Utils.m",
    "client/iOS/Models/Bookmark.m",
    "client/iOS/Models/Encryptor.m",
    "client/iOS/Models/RDPSession.m",
    "client/iOS/Views/AdvancedKeyboardView.m",
    "client/iOS/Views/RDPSessionView.m",
    "client/iOS/cmake/ExternalDeps.cmake",
    "client/iOS/cmake/ExternalOpenSSL.cmake",
]


def git(checkout: Path, *args: str) -> str:
    result = subprocess.run(["git", *args], cwd=checkout, capture_output=True, text=True)
    if result.returncode:
        raise ValueError(f"git {' '.join(args)} failed (exit {result.returncode}): {result.stderr.strip()}")
    return result.stdout.strip()


def apply_patch(checkout: Path, patch: Path, expected_sha: str, expected_digest: str, paths: list[str]) -> None:
    checkout = checkout.resolve()
    if git(checkout, "rev-parse", "--show-toplevel") != str(checkout):
        raise ValueError("checkout must be the FreeRDP repository root; create a separate clean clone")
    actual = git(checkout, "rev-parse", "HEAD")
    if actual != expected_sha:
        raise ValueError(f"FreeRDP SHA mismatch: expected {expected_sha}, got {actual}; fetch and check out pinned SHA")
    if git(checkout, "status", "--porcelain", "--untracked-files=all"):
        raise ValueError("checkout is not clean; use a NEW separate clone, never reset/discard the existing checkout")
    if hashlib.sha256(patch.read_bytes()).hexdigest() != expected_digest:
        raise ValueError("patch SHA-256 mismatch; restore the reviewed patch from Modebi git")
    changed = [line.split("\t", 2)[-1] for line in git(checkout, "apply", "--numstat", str(patch)).splitlines()]
    if sorted(changed) != sorted(paths):
        raise ValueError(f"patch paths mismatch: expected {sorted(paths)}, got {sorted(changed)}")
    # --index verifies BOTH the pinned index blobs and worktree preimages; no fuzzy application.
    git(checkout, "apply", "--index", "--check", str(patch))
    git(checkout, "apply", "--index", str(patch))
    if git(checkout, "diff", "--cached", "--binary") + "\n" != patch.read_text():
        raise ValueError("postimage mismatch: patch applied but staged diff differs; do not build")
    print(f"PATCH_OK upstream={actual} files={len(paths)} patch_sha256={expected_digest}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path, help="new clean FreeRDP checkout; NEVER the original dirty spike checkout")
    args = parser.parse_args()
    try:
        apply_patch(args.checkout, PATCH, UPSTREAM_SHA, PATCH_SHA256, PATHS)
    except (ValueError, OSError) as exc:
        print(f"PATCH_FAILED: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
