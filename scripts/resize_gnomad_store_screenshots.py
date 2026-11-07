#!/usr/bin/env python3
"""Prepare supplied GNOMAD portrait screenshots for the store's accepted sizes.

The sources are 1170x2532 portrait captures. Each is center-cropped by only a
few edge pixels to preserve its native aspect ratio, then resized with LANCZOS.
Landscape formats are intentionally not produced: these supplied captures are
portrait screenshots, and forcing them into a landscape frame would create an
inappropriate letterboxed/cropped store image.
"""
from pathlib import Path
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = Path('/home/bud/.hermes/cache/images')
OUT = ROOT / 'marketing-assets' / 'app-store' / 'screenshots'
PORTRAIT_SIZES = ((1179, 2556), (1206, 2622))

SOURCES = [
    ('01-lock-screen', 'img_517c7ec4ba8e.jpeg'),
    ('02-machines-home', 'img_9e96640135b0.jpeg'),
    ('03-connection-settings', 'img_f414dbe9144b.jpeg'),
    ('04-negotiating-session', 'img_1ea04c04b1c2.jpeg'),
    ('05-adapting-desktop', 'img_36c70694682f.jpeg'),
    ('06-terminal-safety', 'img_c3c3d6614e63.jpeg'),
    ('07-terminal', 'img_4a01f885824f.jpeg'),
    ('08-remote-desktop', 'img_1c2a04255989.jpeg'),
]


def cover_crop(image: Image.Image, target_size: tuple[int, int]) -> Image.Image:
    """Crop just enough to fill target without letterboxing, centered safely."""
    sw, sh = image.size
    tw, th = target_size
    source_ratio = sw / sh
    target_ratio = tw / th
    if source_ratio > target_ratio:
        # Source is microscopically wider: remove symmetric side slivers.
        cropped_width = round(sh * target_ratio)
        left = (sw - cropped_width) // 2
        image = image.crop((left, 0, left + cropped_width, sh))
    elif source_ratio < target_ratio:
        cropped_height = round(sw / target_ratio)
        top = (sh - cropped_height) // 2
        image = image.crop((0, top, sw, top + cropped_height))
    return image.resize(target_size, Image.Resampling.LANCZOS)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for ordinal, source_name in SOURCES:
        source = SOURCE_DIR / source_name
        if not source.exists():
            raise SystemExit(f'Missing source screenshot: {source}')
        with Image.open(source) as raw:
            image = raw.convert('RGB')
        if image.height <= image.width:
            raise SystemExit(f'Expected portrait screenshot, got {image.size}: {source}')
        for w, h in PORTRAIT_SIZES:
            output = OUT / f'{ordinal}-{w}x{h}.png'
            rendered = cover_crop(image, (w, h))
            # Gentle final sharpening offsets ordinary screenshot JPEG softness.
            rendered = rendered.filter(ImageFilter.UnsharpMask(radius=0.8, percent=45, threshold=5))
            rendered.save(output, 'PNG', optimize=True)
            print(f'Wrote {output.name}')


if __name__ == '__main__':
    main()
