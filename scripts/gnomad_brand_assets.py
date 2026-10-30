#!/usr/bin/env python3
"""Generate the GNOMAD brand assets from one set of vector coordinates.

docs/gnomad-redesign-spec.md section 5 requires an editable vector master on a
128 x 128 unit grid with every mascot variant derived from it. This script is
that master: it writes the SVGs under ``assets/gnomad/`` and renders the
1024 px app icon with Pillow (no SVG rasterizer needed -- cubic Beziers are
flattened here).

The same coordinates are hand-ported to:
  * apps/ios/GnomadUI/Sources/GnomadUI/Branding/GnomadMascot.swift (SwiftUI)
  * GnomadFreeRDPDiagnosticSessionViewController.m (UIBezierPath, Node symbol)
Change all three together.

Usage: python3 scripts/gnomad_brand_assets.py [--out assets/gnomad]
"""

from __future__ import annotations

import argparse
import math
import shutil
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent

# --- Canonical palette (spec 2.1 / 2.3) -------------------------------------
BG = "#211A2E"
TANGERINE = "#FF9A55"
LAVENDER = "#B6A3E3"
IVORY = "#FFF8EF"
FACE = "#100D16"
HOOD_STOPS = [(0.0, "#FFD09A"), (0.37, "#FF9A55"), (0.62, "#EF8269"), (1.0, "#B6A3E3")]

# --- Geometry on the 128-unit grid (spec 5.1) --------------------------------
# Each path: list of ("M", x, y) / ("C", c1x, c1y, c2x, c2y, x, y) / ("L", x, y).
HOOD = [
    ("M", 67, 10),
    ("C", 77, 10, 83, 17, 89, 27),
    ("C", 99, 43, 107, 61, 107, 78),
    ("C", 107, 95, 96, 104, 80, 104),
    ("L", 50, 104),
    ("C", 32, 104, 21, 95, 21, 80),
    ("C", 21, 63, 31, 44, 45, 27),
    ("C", 52, 18, 58, 10, 67, 10),
]
FACE_PATH = [
    ("M", 65, 42),
    ("C", 77, 42, 92, 61, 92, 76),
    ("C", 92, 86, 85, 91, 75, 91),
    ("L", 55, 91),
    ("C", 45, 91, 38, 85, 38, 76),
    ("C", 38, 61, 53, 42, 65, 42),
]
# The ">" chevron and "_" bar, stroked with round caps.
PROMPT_CHEVRON = [(51, 63), (59, 70), (51, 77)]
PROMPT_BAR = [(63, 78), (76, 78)]
PROMPT_WIDTH = 5.5
# Detached feet: (cx, cy, rx, ry, color). 5-8 unit gap below the hood (y=104).
FEET = [(45, 114, 8.0, 5.5, LAVENDER), (85, 112.5, 8.5, 5.5, TANGERINE)]

# --- Expression variants (spec 5.2) ------------------------------------------
# rotation (deg, around the base centre), dy, feet overrides, face kind, accents.
VARIANTS = {
    "default": dict(rotate=0, dy=0, feet=None, face="prompt", accents=[]),
    "walking": dict(
        rotate=-6, dy=0,
        feet=[(40, 111, 8.0, 5.5, LAVENDER), (88, 115, 8.5, 5.5, TANGERINE)],
        face="prompt",
        accents=[("line", (104, 44), (114, 40), TANGERINE), ("line", (106, 54), (118, 54), TANGERINE),
                 ("line", (104, 64), (114, 68), TANGERINE)],
    ),
    "happy": dict(
        rotate=5, dy=0, feet=None, face="prompt",
        accents=[("line", (108, 86), (116, 82), TANGERINE), ("line", (110, 96), (119, 97), TANGERINE),
                 ("line", (104, 76), (110, 69), TANGERINE)],
    ),
    "curious": dict(rotate=0, dy=0, feet=None, face="prompt", accents=[("question", (104, 16), None, LAVENDER)]),
    "sleepy": dict(rotate=0, dy=3, feet=None, face="sleepy", accents=[]),
    "sad": dict(rotate=4, dy=2, feet=None, face="sad", accents=[]),
}


def _cubic(p0, p1, p2, p3, steps=24):
    for i in range(1, steps + 1):
        t = i / steps
        mt = 1 - t
        yield (
            mt**3 * p0[0] + 3 * mt * mt * t * p1[0] + 3 * mt * t * t * p2[0] + t**3 * p3[0],
            mt**3 * p0[1] + 3 * mt * mt * t * p1[1] + 3 * mt * t * t * p2[1] + t**3 * p3[1],
        )


def flatten(path):
    pts = []
    cur = None
    for cmd in path:
        if cmd[0] == "M":
            cur = (cmd[1], cmd[2])
            pts.append(cur)
        elif cmd[0] == "L":
            cur = (cmd[1], cmd[2])
            pts.append(cur)
        else:
            c1, c2, end = (cmd[1], cmd[2]), (cmd[3], cmd[4]), (cmd[5], cmd[6])
            pts.extend(_cubic(cur, c1, c2, end))
            cur = end
    return pts


def svg_d(path):
    out = []
    for cmd in path:
        out.append(cmd[0] + " " + " ".join(f"{v:g}" for v in cmd[1:]))
    return " ".join(out) + " Z"


def _gradient_def(gid):
    stops = "".join(f'<stop offset="{o:g}" stop-color="{c}"/>' for o, c in HOOD_STOPS)
    return f'<linearGradient id="{gid}" x1="1" y1="0" x2="0" y2="1">{stops}</linearGradient>'


def face_svg(kind, ink=IVORY):
    if kind == "prompt":
        chevron = " ".join(f"{x:g},{y:g}" for x, y in PROMPT_CHEVRON)
        (bx0, by0), (bx1, by1) = PROMPT_BAR
        return (
            f'<polyline points="{chevron}" fill="none" stroke="{ink}" stroke-width="{PROMPT_WIDTH}" '
            f'stroke-linecap="round" stroke-linejoin="round"/>'
            f'<line x1="{bx0}" y1="{by0}" x2="{bx1}" y2="{by1}" stroke="{ink}" stroke-width="{PROMPT_WIDTH}" '
            f'stroke-linecap="round"/>'
        )
    if kind == "sleepy":
        return (
            f'<path d="M 49 70 Q 55 76 61 70" fill="none" stroke="{ink}" stroke-width="4" stroke-linecap="round"/>'
            f'<path d="M 69 70 Q 75 76 81 70" fill="none" stroke="{ink}" stroke-width="4" stroke-linecap="round"/>'
        )
    # sad: two small eyes and a worried mouth
    return (
        f'<circle cx="55" cy="68" r="3.2" fill="{ink}"/><circle cx="75" cy="68" r="3.2" fill="{ink}"/>'
        f'<path d="M 58 83 Q 65 77 72 83" fill="none" stroke="{ink}" stroke-width="4" stroke-linecap="round"/>'
    )


def accent_svg(accent):
    kind, a, b, color = accent
    if kind == "line":
        return (f'<line x1="{a[0]}" y1="{a[1]}" x2="{b[0]}" y2="{b[1]}" stroke="{color}" '
                f'stroke-width="3.5" stroke-linecap="round"/>')
    x, y = a
    return (
        f'<path d="M {x - 5} {y - 3} C {x - 5} {y - 10} {x + 6} {y - 10} {x + 6} {y - 3} '
        f'C {x + 6} {y + 2} {x} {y + 2} {x} {y + 7}" fill="none" stroke="{color}" stroke-width="3.5" '
        f'stroke-linecap="round"/><circle cx="{x}" cy="{y + 13}" r="2.2" fill="{color}"/>'
    )


def mascot_svg(variant="default", feet=True, standalone=True, gid="hood"):
    v = VARIANTS[variant]
    body = (
        f'<g transform="translate(0 {v["dy"]}) rotate({v["rotate"]} 64 104)">'
        f'<path d="{svg_d(HOOD)}" fill="url(#{gid})"/>'
        f'<path d="{svg_d(FACE_PATH)}" fill="{FACE}"/>'
        f'{face_svg(v["face"])}</g>'
    )
    feet_svg = ""
    if feet:
        for cx, cy, rx, ry, color in (v["feet"] or FEET):
            feet_svg += f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="{color}"/>'
    accents = "".join(accent_svg(a) for a in v["accents"])
    inner = f"<defs>{_gradient_def(gid)}</defs>{body}{feet_svg}{accents}"
    if not standalone:
        return inner
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">{inner}</svg>\n'


def logo_svg(kind):
    mono = kind == "monochrome"
    if mono:
        mark = (f'<path d="{svg_d(HOOD)}" fill="{IVORY}"/><path d="{svg_d(FACE_PATH)}" fill="{BG}"/>'
                f'{face_svg("prompt", ink=IVORY)}'
                + "".join(f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="{IVORY}"/>'
                          for cx, cy, rx, ry, _ in FEET))
    else:
        mark = mascot_svg("default", standalone=False, gid="logoHood")
    width = 520 if kind != "compact" else 420
    expansion = "" if kind == "compact" else (
        f'<text x="150" y="104" font-family="IBM Plex Mono, monospace" font-size="15" letter-spacing="1.6" '
        f'fill="{IVORY}" fill-opacity="0.8">GNOMAD’s Not On My Actual Desk.</text>'
    )
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} 128" width="{width}" height="128">'
        f'<g>{mark}</g>'
        f'<text x="150" y="80" font-family="Geist, sans-serif" font-weight="800" font-size="64" '
        f'letter-spacing="-1.5" fill="{IVORY}">GNOMAD</text>{expansion}</svg>\n'
    )


def symbol_svg():
    return mascot_svg("default", feet=False)


# --- Raster app icon ----------------------------------------------------------

def _hex(c):
    c = c.lstrip("#")
    return tuple(int(c[i:i + 2], 16) for i in (0, 2, 4))


def _lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def _hood_color(t):
    for (o0, c0), (o1, c1) in zip(HOOD_STOPS, HOOD_STOPS[1:]):
        if t <= o1:
            return _lerp(_hex(c0), _hex(c1), (t - o0) / (o1 - o0))
    return _hex(HOOD_STOPS[-1][1])


def render_icon(path: Path, size=1024):
    from PIL import Image, ImageDraw, ImageFilter

    ss = 2  # supersample
    S = size * ss
    # Background: aubergine with a gentle radial light toward upper centre.
    bg = Image.new("RGB", (S, S), _hex("#1B1426"))
    px = bg.load()
    base, light = _hex("#1A1424"), _hex("#3A2C4E")
    cx, cy = S * 0.5, S * 0.36
    maxd = math.hypot(S * 0.62, S * 0.7)
    for y in range(0, S, 2):
        for x in range(0, S, 2):
            t = min(1.0, math.hypot(x - cx, y - cy) / maxd)
            col = _lerp(light, base, t ** 0.9)
            px[x, y] = col
            if x + 1 < S:
                px[x + 1, y] = col
            if y + 1 < S:
                px[x, y + 1] = col
                if x + 1 < S:
                    px[x + 1, y + 1] = col

    # Hood occupies ~68% of width / ~74% of height (spec 5.4); symbol bbox
    # x21..107 (86 units), y10..104 (94 units).
    scale = S * 0.68 / 86.0
    ox = S / 2 - (21 + 107) / 2 * scale
    oy = S * 0.47 - (10 + 104) / 2 * scale  # optically above centre

    def tf(pts):
        return [(ox + x * scale, oy + y * scale) for x, y in pts]

    hood_pts = tf(flatten(HOOD))
    # Gradient-filled hood via mask.
    grad = Image.new("RGB", (S, S))
    gp = grad.load()
    x0, y0 = ox + 21 * scale, oy + 10 * scale
    w, h = 86 * scale, 94 * scale
    for y in range(int(y0) - 2, int(y0 + h) + 3, 2):
        for x in range(int(x0) - 2, int(x0 + w) + 3, 2):
            # 135deg: top-right (t=0) -> bottom-left (t=1)
            u = ((x0 + w - x) / w + (y - y0) / h) / 2
            col = _hood_color(min(1, max(0, u)))
            for dx in (0, 1):
                for dy in (0, 1):
                    if 0 <= x + dx < S and 0 <= y + dy < S:
                        gp[x + dx, y + dy] = col
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).polygon(hood_pts, fill=255)

    # Restrained glow (spec 2.3) under the hood.
    glow = mask.filter(ImageFilter.GaussianBlur(S * 0.03))
    glow_layer = Image.new("RGB", (S, S), _hex(TANGERINE))
    bg = Image.composite(glow_layer, bg, glow.point(lambda v: int(v * 0.22)))
    bg.paste(grad, (0, 0), mask)

    d = ImageDraw.Draw(bg)
    d.polygon(tf(flatten(FACE_PATH)), fill=_hex(FACE))
    lw = int(PROMPT_WIDTH * scale)
    chevron = tf(PROMPT_CHEVRON)
    d.line(chevron, fill=_hex(IVORY), width=lw, joint="curve")
    bar = tf(PROMPT_BAR)
    d.line(bar, fill=_hex(IVORY), width=lw)
    for p in chevron[::2] + chevron[1:2] + bar:
        r = lw / 2
        d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=_hex(IVORY))

    bg = bg.resize((size, size), Image.LANCZOS)
    path.parent.mkdir(parents=True, exist_ok=True)
    bg.save(path, "PNG", optimize=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default=str(REPO / "assets" / "gnomad"))
    parser.add_argument("--skip-icon", action="store_true")
    parser.add_argument("--install-icon", action="store_true",
                        help="also copy the rendered icon into both iOS build paths")
    args = parser.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    (out / "mascot-master.svg").write_text(mascot_svg("default"))
    for name in VARIANTS:
        (out / f"mascot-{name}.svg").write_text(mascot_svg(name))
    (out / "symbol-hood.svg").write_text(symbol_svg())
    for kind in ("full", "compact", "monochrome"):
        (out / f"logo-{kind}.svg").write_text(logo_svg(kind))

    if not args.skip_icon:
        icon = out / "app-icon-1024.png"
        render_icon(icon)
        if args.install_icon:
            for dest in (
                REPO / "apps/ios/branding/gnomad-icon.png",
                REPO / "apps/ios/Gnomad/Assets.xcassets/AppIcon.appiconset/gnomad-icon.png",
            ):
                shutil.copyfile(icon, dest)
    print(f"wrote GNOMAD assets to {out}")


if __name__ == "__main__":
    main()
