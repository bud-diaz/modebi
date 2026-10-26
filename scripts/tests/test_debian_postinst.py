#!/usr/bin/env python3
"""Debian maintainer-script regressions that must work under /bin/sh (dash)."""
from __future__ import annotations

import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
POSTINST = ROOT / "host/packaging/debian/postinst"


def test_postinst_rewrites_user_override_path_with_posix_sh() -> None:
    """The package postinst runs under dash, not Bash."""
    text = POSTINST.read_text(encoding="utf-8")
    assert '${old/modebid.service.d/gnomad.service.d}' not in text
    assert 'new="$(dirname "$old")/../gnomad.service.d/override.conf"' in text

    old = "/home/bud/.config/systemd/user/modebid.service.d/override.conf"
    result = subprocess.run(
        [
            "/bin/sh",
            "-c",
            'old="$1"; new="$(dirname "$old")/../gnomad.service.d/override.conf"; printf "%s\\n" "$new"',
            "sh",
            old,
        ],
        check=True,
        text=True,
        capture_output=True,
    )
    assert result.stdout.strip() == "/home/bud/.config/systemd/user/modebid.service.d/../gnomad.service.d/override.conf"
