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
