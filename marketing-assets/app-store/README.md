# GNOMAD store-promotion assets

Prepared from the shipped GNOMAD brand icon and palette for store header and search-result placements.

## Upload picks

The supplied final artwork has replaced the generated assets whose accepted dimensions match its native composition:

- **Header — 5244 × 2950:** `gnomad-header-5244x2950.png` (the supplied 16:9 artwork).
- **Search results — 3840 × 2560:** `gnomad-search-results-3840x2560.png` (the supplied 3:2 artwork).
- **Search results — 1920 × 1280:** `gnomad-search-results-1920x1280.png` (the supplied 3:2 artwork).

The remaining files in this directory are the earlier generated alternates. They remain only as fallback variants if the submission form requests a different slot/size.

## Supplied-art copy and positioning

The replacement artwork uses the supplied GNOMAD title, expanded name, “Your Ubuntu Desktop. Anywhere.” positioning, native SwiftUI/RDP fallback, and the companion-enabled apps/files/terminal story. It is conceptual product art rather than a literal capture of a shipping screen.

Before submission, verify the final copy against the current build and listing text. In particular, the listing now supports **Windows** as well as Ubuntu, while this supplied artwork highlights Ubuntu.

## Re-rendering replacement files

From the repository root:

```bash
python3 scripts/replace_gnomad_store_assets_from_supplied_art.py
```

This recreates the three replacement PNGs from the supplied source artwork cached in this Hermes session.
