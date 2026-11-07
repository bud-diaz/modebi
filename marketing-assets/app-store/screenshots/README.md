# GNOMAD App Store screenshots

All eight supplied screenshots are **portrait** (1170 × 2532). They have been prepared at both accepted portrait device sizes:

- `1179 × 2556`
- `1206 × 2622`

Each filename carries its sequence and subject so the proposed store order is preserved:

1. Lock screen
2. Machines home
3. Connection settings
4. Negotiating session
5. Adapting desktop
6. Terminal safety notice
7. Terminal
8. Remote desktop

The source and destination aspect ratios differ by less than 0.5%. Each export is a centered cover resize; only a 1–2 px sliver at each side was removed where necessary, with no meaningful content crop or letterboxing.

No 2556 × 1179 or 2622 × 1206 landscape exports were made because none of the provided screenshots are landscape captures. Supplying portrait images inside a landscape canvas would create black bars and is not appropriate for a store screenshot slot.

Regenerate from the repository root with:

```bash
python3 scripts/resize_gnomad_store_screenshots.py
```
