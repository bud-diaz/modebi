#!/usr/bin/env python3
"""Render GNOMAD store-promotion artwork from the shipping brand icon.

Outputs header and search-result variants in the three supplied upload sizes.
No external image-generation or network dependency is required.
"""
from __future__ import annotations

import math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "marketing-assets" / "app-store"
ICON = ROOT / "assets" / "gnomad" / "app-icon-1024.png"

BG = (33, 26, 46)
PLUM = (52, 42, 67)
TANGERINE = (255, 154, 85)
LAVENDER = (182, 163, 227)
IVORY = (255, 248, 239)
MUTED = (210, 198, 225)

FONT_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
FONT_REG = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
FONT_MONO = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"


def font(path: str, px: int):
    return ImageFont.truetype(path, px)


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def rounded_mask(size, radius):
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, *size), radius=radius, fill=255)
    return mask


def background(w, h):
    im = Image.new("RGB", (w, h), BG)
    p = im.load()
    # Calm radial aubergine light: brighter around the device, dark at edges.
    cx, cy = w * 0.73, h * 0.42
    md = math.hypot(w * .75, h * .72)
    for y in range(h):
        for x in range(w):
            d = math.hypot(x - cx, y - cy) / md
            p[x, y] = lerp((67, 49, 91), (24, 19, 34), min(1, d) ** .82)
    # low-contrast network arcs
    overlay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)
    for i, alpha in enumerate((38, 26, 16)):
        box = (w * (.44 - i * .07), h * (.12 + i * .07), w * (1.14 + i * .08), h * (1.00 + i * .10))
        d.arc(box, 205, 322, fill=(*LAVENDER, alpha), width=max(3, w // 700))
    im = Image.alpha_composite(im.convert("RGBA"), overlay)
    # subtle grain so the flat gradient feels intentional
    grain = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    gp = grain.load()
    for y in range(0, h, 3):
        for x in range(0, w, 3):
            n = ((x * 73856093 ^ y * 19349663) & 15) - 8
            gp[x, y] = (255, 248, 239, max(0, n // 2 + 3))
    return Image.alpha_composite(im, grain)


def draw_mountain(draw, rect):
    x0, y0, x1, y1 = rect
    w, h = x1 - x0, y1 - y0
    # Remote desktop wallpaper, deliberately generic—not a screenshot claim.
    draw.rectangle(rect, fill=(56, 22, 67))
    for yy in range(int(y0), int(y1)):
        t = (yy-y0)/h
        c = lerp((111, 40, 88), (31, 22, 59), t)
        draw.line((x0, yy, x1, yy), fill=c)
    draw.polygon([(x0, y1), (x0+w*.17, y0+h*.50), (x0+w*.35, y0+h*.75), (x0+w*.55, y0+h*.22), (x0+w*.75, y0+h*.72), (x1, y0+h*.38), (x1,y1)], fill=(76, 29, 100))
    draw.polygon([(x0+w*.29, y1), (x0+w*.55, y0+h*.22), (x0+w*.68, y0+h*.68), (x0+w*.85,y0+h*.43), (x1,y1)], fill=(125, 45, 110))
    draw.polygon([(x0+w*.50,y0+h*.33), (x0+w*.55,y0+h*.22), (x0+w*.61,y0+h*.40)], fill=(215, 86, 117))
    draw.polygon([(x0+w*.80,y1), (x0+w*.91,y0+h*.50), (x1,y0+h*.38), (x1,y1)], fill=(244, 112, 87))


def phone(im, x, y, pw, ph):
    # Device shadow
    shadow = Image.new("RGBA", im.size, (0,0,0,0))
    sd = ImageDraw.Draw(shadow)
    r = int(pw*.11)
    sd.rounded_rectangle((x+pw*.025, y+ph*.035, x+pw*1.025, y+ph*1.035), radius=r, fill=(0,0,0,130))
    shadow = shadow.filter(ImageFilter.GaussianBlur(max(12, int(pw*.055))))
    im.alpha_composite(shadow)
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((x,y,x+pw,y+ph), radius=r, fill=(17,14,25), outline=(196,164,239), width=max(3,int(pw*.012)))
    inset = int(pw*.042)
    screen = (x+inset,y+inset,x+pw-inset,y+ph-inset)
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(screen, radius=int(pw*.075), fill=255)
    content = Image.new("RGBA", im.size, (0,0,0,0))
    cd = ImageDraw.Draw(content)
    draw_mountain(cd, screen)
    # Desktop chrome and a few non-readable app dots
    cd.rectangle((screen[0],screen[1],screen[2],screen[1]+ph*.035), fill=(18,15,26))
    for i,c in enumerate((TANGERINE,LAVENDER,(160,220,170))):
        cy = screen[1]+ph*(.16+i*.095)
        cd.ellipse((screen[0]+pw*.045,cy,screen[0]+pw*.09,cy+pw*.045), fill=c)
    im.paste(content, (0,0), mask)
    # Dynamic-island-like top sensor
    d.rounded_rectangle((x+pw*.35,y+ph*.028,x+pw*.65,y+ph*.057), radius=int(pw*.05), fill=(8,7,12))
    # Crisp home indicator
    d.rounded_rectangle((x+pw*.35,y+ph*.94,x+pw*.65,y+ph*.952), radius=10, fill=(IVORY[0],IVORY[1],IVORY[2],185))


def monitor(im, x, y, mw, mh):
    d = ImageDraw.Draw(im)
    glow = Image.new("RGBA", im.size, (0,0,0,0))
    gd = ImageDraw.Draw(glow)
    gd.rounded_rectangle((x-mw*.04,y-mh*.04,x+mw*1.04,y+mh*1.04), radius=int(mw*.07), fill=(*TANGERINE,80))
    im.alpha_composite(glow.filter(ImageFilter.GaussianBlur(max(8,int(mw*.06)))))
    d.rounded_rectangle((x,y,x+mw,y+mh), radius=int(mw*.04), fill=(15,12,23), outline=(182,163,227), width=max(3,int(mw*.008)))
    screen=(x+mw*.035,y+mh*.055,x+mw*.965,y+mh*.89)
    draw_mountain(d,screen)
    d.rectangle((screen[0],screen[1],screen[2],screen[1]+mh*.045),fill=(16,13,25))
    d.line((x+mw*.47,y+mh*.99,x+mw*.53,y+mh*.99), fill=LAVENDER,width=max(3,int(mw*.016)))
    d.line((x+mw*.5,y+mh*.90,x+mw*.5,y+mh*.99), fill=LAVENDER,width=max(3,int(mw*.012)))


def type_text(d, xy, text, f, fill, spacing=0):
    x, y = xy
    for char in text:
        d.text((x,y), char, font=f, fill=fill)
        x += d.textlength(char, font=f) + spacing


def render(kind, w, h, out):
    im = background(w,h)
    d = ImageDraw.Draw(im)
    s = min(w/3840, h/2560)
    # right-side connected devices
    phone(im, int(w*.67), int(h*.19), int(w*.205), int(h*.67))
    monitor(im, int(w*.47), int(h*.47), int(w*.25), int(h*.25))
    # connective glow
    layer = Image.new("RGBA", im.size, (0,0,0,0))
    ld=ImageDraw.Draw(layer)
    ld.line((w*.60,h*.58,w*.72,h*.49),fill=(*TANGERINE,130),width=max(5,int(18*s)))
    ld.line((w*.60,h*.58,w*.72,h*.49),fill=(*IVORY,170),width=max(2,int(4*s)))
    im.alpha_composite(layer.filter(ImageFilter.GaussianBlur(max(1,int(2*s)))))
    d = ImageDraw.Draw(im)

    if kind == "header":
        ix, iy, isz = int(w*.105), int(h*.175), int(w*.11)
        icon = Image.open(ICON).convert("RGBA").resize((isz,isz),Image.Resampling.LANCZOS)
        # Icon becomes a polished rounded identity tile.
        im.alpha_composite(icon,(ix,iy))
        type_text(d,(int(w*.105),int(h*.335)),"GNOMAD",font(FONT_BOLD,int(145*s)),IVORY,spacing=1*s)
        d.text((int(w*.11),int(h*.465)),"YOUR DESKTOP, ANYWHERE.",font=font(FONT_MONO,int(38*s)),fill=LAVENDER)
        d.text((int(w*.11),int(h*.54)),"A mobile-first home for your Linux",font=font(FONT_REG,int(53*s)),fill=IVORY)
        d.text((int(w*.11),int(h*.595)),"or Windows computer.",font=font(FONT_REG,int(53*s)),fill=IVORY)
        d.rounded_rectangle((int(w*.11),int(h*.72),int(w*.36),int(h*.775)), radius=int(28*s), fill=(*TANGERINE,255))
        d.text((int(w*.135),int(h*.733)),"Connect on your LAN or VPN",font=font(FONT_BOLD,int(25*s)),fill=BG)
    else:
        # Optimized for a tight search-result / browse card: identity in first glance.
        ix, iy, isz = int(w*.105), int(h*.18), int(w*.145)
        icon=Image.open(ICON).convert("RGBA").resize((isz,isz),Image.Resampling.LANCZOS)
        im.alpha_composite(icon,(ix,iy))
        type_text(d,(int(w*.105),int(h*.39)),"GNOMAD",font(FONT_BOLD,int(130*s)),IVORY,spacing=1*s)
        d.text((int(w*.11),int(h*.51)),"Your Linux or Windows desktop, anywhere",font=font(FONT_REG,int(42*s)),fill=LAVENDER)
        d.text((int(w*.11),int(h*.62)),"Native home. Full desktop when you need it.",font=font(FONT_REG,int(34*s)),fill=MUTED)
    out.parent.mkdir(parents=True,exist_ok=True)
    im.convert("RGB").save(out,"PNG",optimize=True)


def main():
    sizes=[(5244,2950),(3840,2560),(1920,1280)]
    for kind in ("header","search-results"):
        for w,h in sizes:
            render(kind,w,h,OUT/f"gnomad-{kind}-{w}x{h}.png")
    print(f"Wrote 6 PNG assets to {OUT}")

if __name__ == "__main__":
    main()
