#!/usr/bin/env python3
from pathlib import Path

source = Path(__file__).resolve().parents[2] / "docs" / "ios-device-build.md"
print(source.read_text(encoding="utf-8"))
