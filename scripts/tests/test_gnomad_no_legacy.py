#!/usr/bin/env python3
"""Temporary GNOMAD rename guard; remove migration allowances after all hosts upgrade."""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HISTORY = {
    "HANDOFF.md",
    "HANDOFF-windows.md",
    "docs/gnomad-finish-plan.md",
    "docs/codex-brief-windows-step2-cde.md",  # completed parallel-work brief
    "docs/host-compatibility-matrix.md",  # dated verification log; current comparison table is GNOMAD
    "docs/mvp-dogfood-results.md",  # historical product comparison
    "docs/portrait-desktop-spike.md",  # historical device/host acceptance record
    "Gnomad_Product_ Concept.md",
}
# Historical plans/logs intentionally retain the names as written at the time.
HISTORY_PREFIXES = (".hermes/plans/", "docs/2026-", "docs/20")
# Temporary migration references: remove together with migration code after every known host upgrades.
MIGRATION_FILES = {
    "host/gnomadd/src/main.rs",  # one-time Linux state migration + deprecated-env warning
    "host/packaging/debian/postinst",  # package/service/config migration
    "host/packaging/debian/postrm",  # preserves old user config while cleaning only GNOMAD paths
    "host/packaging/debian/control",  # Replaces/Conflicts/Provides transition metadata
    "scripts/tests/test_gnomad_no_legacy.py",  # this guard's own name and allowlist
    "scripts/tests/test_debian_postinst.py",  # verifies the one-time Debian service-path migration
    "scripts/validate_structure.py",  # invokes the guard and validates historical migration state
}
REPO_URL_OR_CHECKOUT = (
    "github.com/bud-diaz/modebi",
    "bud-diaz/modebi",
    "~/modebi",
    "$home/modebi",
    "/home/bud/modebi",
)


def tracked_and_untracked_files() -> list[str]:
    tracked = subprocess.run(
        ["git", "ls-files", "-z"], cwd=ROOT, check=True, capture_output=True
    ).stdout.split(b"\0")
    untracked = subprocess.run(
        ["git", "ls-files", "--others", "--exclude-standard", "-z"],
        cwd=ROOT, check=True, capture_output=True
    ).stdout.split(b"\0")
    return sorted({p.decode() for p in tracked + untracked if p})


def contains_forbidden(path: str) -> bool:
    try:
        data = (ROOT / path).read_bytes()
    except (OSError, IsADirectoryError):
        return False
    return any(marker in data for marker in (b"modebi", b"Modebi", b"MODEBI"))


def allowed(path: str) -> bool:
    if path in HISTORY or path.startswith(HISTORY_PREFIXES):
        return True
    if path in MIGRATION_FILES:
        return True
    try:
        text = (ROOT / path).read_text(encoding="utf-8", errors="ignore").lower()
    except OSError:
        return False
    return any(value in text for value in REPO_URL_OR_CHECKOUT)


def main() -> int:
    violations = [p for p in tracked_and_untracked_files() if contains_forbidden(p) and not allowed(p)]
    if violations:
        print("Unexpected legacy product-name references:")
        print("\n".join(f"  {p}" for p in violations))
        return 1
    print("NO_MODEBI_GUARD_OK")
    return 0


def test_guard_flags_retired_modebi_name(tmp_path, monkeypatch):
    (tmp_path / "sample.txt").write_text("Modebi", encoding="utf-8")
    monkeypatch.setattr(sys.modules[__name__], "ROOT", tmp_path)
    assert contains_forbidden("sample.txt")


def test_guard_allows_current_gnomad_name(tmp_path, monkeypatch):
    (tmp_path / "sample.txt").write_text("GNOMAD", encoding="utf-8")
    monkeypatch.setattr(sys.modules[__name__], "ROOT", tmp_path)
    assert not contains_forbidden("sample.txt")


def test_guard_does_not_match_mode_binding_identifier(tmp_path, monkeypatch):
    (tmp_path / "sample.txt").write_text("inputModeBinding", encoding="utf-8")
    monkeypatch.setattr(sys.modules[__name__], "ROOT", tmp_path)
    assert not contains_forbidden("sample.txt")


def test_guard_allows_real_repository_slug(tmp_path, monkeypatch):
    (tmp_path / "sample.txt").write_text(
        "https://github.com/bud-diaz/modebi", encoding="utf-8"
    )
    monkeypatch.setattr(sys.modules[__name__], "ROOT", tmp_path)
    assert allowed("sample.txt")


if __name__ == "__main__":
    sys.exit(main())
