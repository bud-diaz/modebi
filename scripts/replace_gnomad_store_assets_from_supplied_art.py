#!/usr/bin/env python3
"""Replace GNOMAD store assets with the supplied final artwork.

Mapping follows the artwork's native aspect ratio:
- 3:2 promo image -> Search Results sizes 3840x2560 and 1920x1280.
- 16:9 promo image -> Header size 5244x2950.
"""
from pathlib import Path
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = Path('/home/bud/.hermes/cache/images')
OUT = ROOT / 'marketing-assets' / 'app-store'

REPLACEMENTS = [
    (SOURCE_DIR / 'img_b8145e17d3da.jpeg', [
        OUT / 'gnomad-search-results-3840x2560.png',
        OUT / 'gnomad-search-results-1920x1280.png',
    ]),
    (SOURCE_DIR / 'img_8d68417db3f8.jpeg', [
        OUT / 'gnomad-header-5244x2950.png',
    ]),
]


def render(src_path: Path, destination: Path) -> None:
    with Image.open(src_path) as src:
        image = src.convert('RGB')
    # Inputs already match their intended artwork aspect ratio. LANCZOS preserves
    # all composition rather than cropping product copy or device visuals.
    scaled = image.resize(Image.open(destination).size, Image.Resampling.LANCZOS)
    # A modest post-resize unsharp mask restores edge definition without inventing detail.
    scaled = scaled.filter(ImageFilter.UnsharpMask(radius=1.15, percent=75, threshold=4))
    scaled.save(destination, 'PNG', optimize=True)


def main():
    for src, outputs in REPLACEMENTS:
        if not src.exists():
            raise SystemExit(f'Missing supplied source: {src}')
        for output in outputs:
            if not output.exists():
                raise SystemExit(f'Missing generated asset to replace: {output}')
            render(src, output)
            print(f'Replaced {output.name} from {src.name}')


if __name__ == '__main__':
    main()
