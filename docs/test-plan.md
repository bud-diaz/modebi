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

Still untested: rotation/dynamic resize, background/foreground reconnect, clipboard and host-app launch visibility. Keep steps 6, 8, 11–12, 15 below open; test on-device and capture dated evidence before marking them passed. The potna Ubuntu 26.04 GRD row in `docs/host-compatibility-matrix.md` is partial; GRD-served display server and mirrored/independent session type remain unknown. The 24.04 planned rows remain untested.

## MVP end-to-end journey

1. Install `modebid` on Ubuntu host.
2. Enable/configure RDP for LAN/VPN use.
3. Install Modebi on iPhone.
4. Save one host profile.
5. Connect to desktop RDP.
6. Rotate portrait/landscape.
7. Use keyboard toolbar and touch/trackpad mode.
8. Background for 30 seconds, foreground, reconnect/resume.
9. Pair companion.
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
