"""Launcher icon contract shared by XcodeGen and the Linux cross-build."""
import json
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ICON = ROOT / "apps/ios/branding/gnomad-icon.png"


def test_icon_source_is_an_opaque_1024_square_png():
    data = ICON.read_bytes()
    assert data.startswith(b"\x89PNG\r\n\x1a\n")
    assert data[12:16] == b"IHDR"
    width, height, bit_depth, color_type = struct.unpack(">IIBB", data[16:26])
    assert (width, height, bit_depth, color_type) == (1024, 1024, 8, 2)
    assert len(data) > 10_000


def test_native_target_compiles_actual_app_icon_asset():
    contents = ROOT / "apps/ios/Modebi/Assets.xcassets/AppIcon.appiconset/Contents.json"
    data = json.loads(contents.read_text())
    assert any(row.get("filename") == "gnomad-icon.png" for row in data["images"])
    assert (contents.parent / "gnomad-icon.png").read_bytes() == ICON.read_bytes()
    project = (ROOT / "apps/ios/project.yml").read_text()
    assert "ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon" in project


def test_linux_cross_target_points_at_same_source_icon():
    config = (ROOT / "apps/ios/ModebiLinuxApp/xtool.yml").read_text()
    assert "iconPath: ../branding/gnomad-icon.png" in config
