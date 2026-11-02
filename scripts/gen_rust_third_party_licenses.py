#!/usr/bin/env python3
"""Regenerate THIRD-PARTY-LICENSES-RUST.md from host/Cargo.lock via cargo-about.

Usage: python3 scripts/gen_rust_third_party_licenses.py
Requires `cargo about` (cargo install cargo-about --features cli).
"""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HOST = ROOT / "host"
OUT = ROOT / "THIRD-PARTY-LICENSES-RUST.md"

EXCLUDE_CRATES = {"gnomadd", "gnomad-cli"}  # first-party, not third-party


def run_cargo_about() -> dict:
    proc = subprocess.run(
        ["cargo", "about", "generate", "--workspace", "--format", "json"],
        cwd=HOST,
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        print(proc.stderr, file=sys.stderr)
        raise SystemExit(f"cargo about failed with exit code {proc.returncode}")
    return json.loads(proc.stdout)


def render(data: dict) -> str:
    crates = [
        c["package"]
        for c in data["crates"]
        if c["package"]["name"] not in EXCLUDE_CRATES
    ]
    crates.sort(key=lambda p: (p["name"], p["version"]))

    lines = [
        "# Rust crate licenses (`gnomadd`, `gnomad-cli`)",
        "",
        "Generated from `host/Cargo.lock` via `cargo about generate --workspace "
        "--format json` (cargo-about) and "
        "`scripts/gen_rust_third_party_licenses.py`. Regenerate after any "
        "`host/Cargo.lock` change: `python3 scripts/gen_rust_third_party_licenses.py`.",
        "",
        "## Crates and declared licenses",
        "",
        "| Crate | Version | License |",
        "|---|---|---|",
    ]
    for p in crates:
        lic = p.get("license") or "(see license_file)"
        lines.append(f"| {p['name']} | {p['version']} | {lic} |")

    lines += ["", "## Full license texts", ""]
    licenses = sorted(data["licenses"], key=lambda l: (l["id"], l["name"]))
    for lic in licenses:
        used_by = sorted(
            f"{u['crate']['name']} {u['crate']['version']}"
            for u in lic["used_by"]
            if u["crate"]["name"] not in EXCLUDE_CRATES
        )
        if not used_by:
            continue
        lines.append(f"### {lic['name']} ({lic['id']})")
        lines.append("")
        lines.append("Used by: " + ", ".join(used_by))
        lines.append("")
        lines.append("```")
        lines.append(lic["text"].rstrip())
        lines.append("```")
        lines.append("")

    return "\n".join(lines) + "\n"


def main() -> None:
    data = run_cargo_about()
    OUT.write_text(render(data))
    print(f"Wrote {OUT}")


if __name__ == "__main__":
    main()
