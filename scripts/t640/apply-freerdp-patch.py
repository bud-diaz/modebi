#!/usr/bin/env python3
"""Apply the reviewed iOS patch to a fresh, pinned FreeRDP checkout only."""
from __future__ import annotations

import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import sys

UPSTREAM_SHA = "d66f15c331fa0e9c9a343bbb1930a71e6ff3d9b3"
PATCH_SHA256 = "329fecbb9d44443085dd80427af43e79e8b09fd796c32a06a1025531993fd1b4"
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
        raise ValueError("patch SHA-256 mismatch; restore the reviewed patch from the GNOMAD repository")
    changed = [line.split("\t", 2)[-1] for line in git(checkout, "apply", "--numstat", str(patch)).splitlines()]
    if sorted(changed) != sorted(paths):
        raise ValueError(f"patch paths mismatch: expected {sorted(paths)}, got {sorted(changed)}")
    # --index verifies BOTH the pinned index blobs and worktree preimages; no fuzzy application.
    git(checkout, "apply", "--index", "--check", str(patch))
    git(checkout, "apply", "--index", str(patch))
    # Diff rendering is Git/config dependent (abbreviation width, hunk context,
    # function headers). Compare the index's actual blob identities instead.
    headers = re.findall(
        r"^diff --git a/(.+) b/(.+)\nindex ([0-9a-f]+)\.\.([0-9a-f]+) [0-7]{6}$",
        patch.read_text(), re.MULTILINE,
    )
    if len(headers) != len(paths) or sorted(git(checkout, "diff", "--cached", "--name-only").splitlines()) != sorted(paths):
        raise ValueError("postimage mismatch: staged paths differ from reviewed patch; do not build")
    for source, dest, before, after in headers:
        if source != dest or dest not in paths:
            raise ValueError("postimage mismatch: patch header path differs; do not build")
        if not git(checkout, "rev-parse", f"HEAD:{source}").startswith(before) or not git(checkout, "rev-parse", f":{dest}").startswith(after):
            raise ValueError(f"postimage mismatch: blob identities differ for {dest}; do not build")
    if git(checkout, "diff", "--name-only"):
        raise ValueError("postimage mismatch: worktree differs from staged patch; do not build")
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
