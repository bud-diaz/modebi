#!/usr/bin/env python3
from __future__ import annotations

"""Summarize the current FreeRDP iOS engine-spike status.

This script is intentionally read-only. It lets Linux-side validation distinguish
between GNOMAD's app scaffold and the external upstream FreeRDP build workspace
on the t640 Hackintosh.
"""

from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
DOC = ROOT / "docs" / "rdp-spike.md"
RUNBOOK = ROOT / "scripts" / "t640" / "stage-freerdp-ios-spike-runbook.py"

required = [
    "FreeRDP/iFreeRDP iOS engine spike",
    "d66f15c",
    "CMake 4.4.4",
    "pkgconf 3.0.8",
    "ExternalProject_Add",
    "Simulator validation result: **PASS**",
    "Device-architecture compile/package validation result: **PASS for unsigned arm64 iPhone build**",
    "Mach-O 64-bit executable arm64",
    "not** a real RDP render/control proof",
]

text = DOC.read_text(encoding="utf-8")
missing = [needle for needle in required if needle not in text]
if missing:
    raise SystemExit(f"RDP spike doc missing evidence markers: {missing}")

if not RUNBOOK.exists():
    raise SystemExit(f"missing {RUNBOOK.relative_to(ROOT)}")

# Only markers inside a dated "### YYYY-MM-DD — ..." reconciliation section count as
# proof; historical command output and unqualified prose are not proof markers.
# Markers are scanned across every such section in document order, and a later
# section's marker for the same key supersedes an earlier one -- each dated section
# is a point-in-time update to the running status, not an isolated, one-off record.
sections = re.finditer(r"^### \d{4}-\d{2}-\d{2} — .*$([\s\S]*?)(?=^### |^## |\Z)", text, re.MULTILINE)

# Markdown code fences are examples/logs, not authoritative proof. A gate only
# passes when its key occurs exactly once (per section) with the requested value.
markers: dict[str, list[str]] = {}
for section in sections:
    in_fence = False
    section_markers: dict[str, list[str]] = {}
    for line in section.group(1).splitlines():
        if re.match(r"^\s*(`{3,}|~{3,})", line):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        match = re.fullmatch(r"Proof: ([a-z_]+)=([a-z_]+)", line)
        if match:
            section_markers.setdefault(match.group(1), []).append(match.group(2))
    for key, values in section_markers.items():
        markers[key] = values

def has_proof(key: str, value: str) -> bool:
    return markers.get(key) == [value]


installed = has_proof("signed_device_install", "pass")
connected = has_proof("nla_gfx_connect_redraw", "pass")
controlled = connected and all(
    has_proof(key, "pass") for key in ("pointer_click", "keyboard_typing", "end_disconnect")
)
rotation = "pass" if has_proof("rotation", "scaled_to_fit_verified") else (
    "untested" if has_proof("rotation", "untested") else "not_proven"
)
reconnect = "pass" if has_proof("reconnect", "background_foreground_verified") else (
    "untested" if has_proof("reconnect", "untested") else "not_proven"
)
print(
    "FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c "
    "simulator=pass unsigned_arm64=pass "
    f"signed_device_install={'pass' if installed else 'not_proven'} "
    f"render_control={'pass' if installed and controlled else 'not_proven'} "
    f"rotation={rotation} reconnect={reconnect}"
)
