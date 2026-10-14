#!/usr/bin/env python3
from __future__ import annotations

"""Summarize the current FreeRDP iOS engine-spike status.

This script is intentionally read-only. It lets Linux-side validation distinguish
between Modebi's app scaffold and the external upstream FreeRDP build workspace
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

# Only the dedicated dated reconciliation block can promote device proof;
# historical command output and unqualified prose are not proof markers.
section = re.search(
    r"^### 2026-10-14 — Reconciled physical-device proof\s*$([\s\S]*?)(?=^### |^## |\Z)",
    text,
    re.MULTILINE,
)
proof = section.group(1) if section else ""


def has_proof(key: str, value: str) -> bool:
    return len(re.findall(rf"^Proof: {re.escape(key)}={re.escape(value)}$", proof, re.MULTILINE)) == 1


installed = has_proof("signed_device_install", "pass")
connected = has_proof("nla_gfx_connect_redraw", "pass")
controlled = connected and all(
    has_proof(key, "pass") for key in ("pointer_click", "keyboard_typing", "end_disconnect")
)
rotation = "untested" if has_proof("rotation", "untested") else "not_proven"
reconnect = "untested" if has_proof("reconnect", "untested") else "not_proven"
print(
    "FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c "
    "simulator=pass unsigned_arm64=pass "
    f"signed_device_install={'pass' if installed else 'not_proven'} "
    f"render_control={'pass' if installed and controlled else 'not_proven'} "
    f"rotation={rotation} reconnect={reconnect}"
)
