#!/usr/bin/env python3
from __future__ import annotations

"""Summarize the current FreeRDP iOS engine-spike status.

This script is intentionally read-only. It lets Linux-side validation distinguish
between Modebi's app scaffold and the external upstream FreeRDP build workspace
on the t640 Hackintosh.
"""

from pathlib import Path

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

print("FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven")
