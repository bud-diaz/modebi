# Modebi MVP Test Plan

## Local Linux validation

These checks run on the current Linux workstation and do not prove iOS compilation:

```bash
python3 scripts/validate_structure.py
```

Expected coverage:

- required docs exist;
- XcodeGen manifest parses as YAML;
- app `Info.plist` parses;
- privacy manifest parses;
- asset catalog JSON parses;
- key Swift seams exist textually;
- generated `.xcodeproj` is not checked in.

## t640 / iPhone validation

Run build/signing commands from Terminal.app on the t640 Hackintosh console or Screen Sharing session, not plain SSH. SSH can stage files and poll logs, but codesigning depends on the GUI-unlocked Local Items keychain.

See `docs/ios-device-build.md` for the current runbook.

### 2026-10-14 — reconciled RDP spike gates (not a new test run)

`docs/rdp-spike.md` records separate simulator/unsigned arm64 compilation, signed iPhone 14 (`iPhone14,7`) build/install/launch, NLA+GFX connect/redraw, and manual pointer click/select, keyboard typing and `End` disconnect. Historical `render_control=not_proven` command outputs remain time-specific; the dated proof block is now checked by `scripts/validate_freerdp_spike.py`. Linux checks read evidence; they do **not** rerun Xcode or exercise the phone:

```bash
python3 scripts/validate_structure.py
python3 -m unittest discover -s tests -p 'test_validate_freerdp_spike.py' -v
python3 scripts/validate_freerdp_spike.py
```

**2026-10-16 update — superseded by a real consolidated run.** The paragraph above describes the state before Task 6.2 was actually run end to end; see `docs/host-compatibility-matrix.md`'s 2026-10-16 entries for the full account. Current status of the steps below: 1-4, 6-7, 9-14 verified live on potna with a real iPhone in one continuous pass. Step 5 (background/foreground reconnect) is **not** passing -- a real regression was found (no disconnect/reconnect on backgrounding, despite the 2026-10-15 entry's claim; explicit disconnect in step 15 still works correctly). Step 15 (disconnect/reconnect) passes for the *explicit* disconnect button; the implicit background-triggered path is the step-5 regression. Clipboard is confirmed **not working** (was previously untested, not merely unconfirmed). Session type is confirmed **mirrored**. The 24.04 planned rows in the compatibility matrix remain untested -- everything verified so far is on potna's 26.04 LTS.

## MVP end-to-end journey

1. Install `modebid` on Ubuntu host.
2. Enable/configure RDP for LAN/VPN use.
3. Install GNOMAD on iPhone.
4. Save one host profile.
5. Connect to desktop RDP.
6. Rotate portrait/landscape.
7. Use keyboard toolbar and touch/trackpad mode.
8. Background for 30 seconds, foreground, reconnect/resume.
9. On the Ubuntu host run `gnomad pair`, then enter its one-time code in GNOMAD (`modebi pair` remains a compatibility alias).
10. Discover apps.
11. Launch a host app from native Home.
12. Confirm launched app appears in Desktop fallback.
13. Use native Terminal for `pwd` and `uname -a`.
14. Browse home directory in native Files.
15. Disconnect and reconnect.

## Success metrics

- Time from app open to usable desktop.
- Tap count to launch an app compared with a generic RDP client.
- Portrait readability and touch accuracy.
- Reconnect clarity after iOS backgrounding/network change.
- Companion pairing reliability.
- Honest reporting of unsupported host/session capabilities.
