# Modebi

Modebi is a mobile-first remote Ubuntu environment for iPhone. It combines a native SwiftUI shell, a conventional RDP desktop fallback, and an optional Ubuntu companion service (`modebid`) for app discovery, launching, files, terminal, and session capability reporting.

Modebi is **not** an Ubuntu emulator, an Ubuntu Touch replacement, or a promise that arbitrary Linux desktop apps magically become responsive mobile apps. The MVP proves a narrower promise: one Ubuntu computer should be easier to use from an iPhone than it is through a generic RDP client.

## MVP scope

The v0.1 MVP targets:

- one saved Ubuntu host profile;
- LAN or user-managed VPN connectivity only;
- iOS-first native Home/connection experience;
- RDP desktop rendering with portrait/landscape handling;
- touch input modes, keyboard shortcuts, and reconnect handling;
- optional host pairing and capability discovery;
- host app discovery and launching;
- basic native terminal and file browsing through the companion;
- explicit Desktop fallback at all times.

## Non-goals for v0.1

- Managed cloud relay or public remote access service.
- Multiple simultaneous hosts.
- Android release.
- Universal responsive conversion of Linux GUI apps.
- A new Linux compositor or complete desktop environment.
- Camera, microphone, audio, or notification forwarding.
- App Store monetization or in-app purchase work.

## Initial compatibility target

- Ubuntu 24.04 LTS first.
- GNOME Remote Desktop / Wayland as the first mirrored-session row.
- xrdp / X11 as the first independent-session fallback row.
- One test iPhone first.
- One host profile first.

## Architecture boundary

Modebi has three independent seams:

1. **Native iOS shell** — SwiftUI navigation, host setup, Home, Desktop container, Files, Terminal, Settings.
2. **RDP transport** — protocol-backed adapter so the library choice does not leak into UI code.
3. **Modebi Host companion** — authenticated local service for enhanced capabilities.

Basic RDP must remain useful without `modebid`. Companion features must degrade honestly when unavailable.

## Decision log

| Date | Decision | Why |
| --- | --- | --- |
| 2026-10-12 | RDP engine viability gates shell polish. | If iOS RDP rendering/input is not good enough, native Home polish is premature. |
| 2026-10-12 | Start with Linux-safe scaffold + validation; defer generated Xcode project. | Current local host has no Xcode/XcodeGen/Swift toolchain; generated Xcode files should not be checked in unless explicitly requested. |

## Local validation

This Linux workstation cannot compile iOS code. Use structural validation here, then build/sign on the t640 Hackintosh console session.

```bash
cd /home/bud/modebi
python3 scripts/validate_structure.py
```

When the t640 path is ready, use the runbook under `docs/ios-device-build.md`.

## 2026-10-14 RDP spike evidence status

Historical simulator and unsigned arm64 builds do not prove physical device control. The later signed build/install/launch on iPhone 14 (`iPhone14,7`), NLA+GFX connection/redraw callbacks, and manual pointer click/select, typing, and `End` disconnect **are evidenced** in `docs/rdp-spike.md` and `HANDOFF.md`. This is a reconciliation of prior 2026-10-13 evidence, not a new iPhone run. Rotation/resize and background/reconnect have **not** been tested. Run `python3 scripts/validate_freerdp_spike.py` to check the dated proof markers; it does not build or test the iOS app.

The observed host is potna/Ubuntu 26.04 with GRD listening on port 3390, not the planned Ubuntu 24.04 target. Do not infer GRD-served display-server mode or mirrored/independent session type from a local Wayland login session. See `docs/host-compatibility-matrix.md` for the partial row and open checks; the original 24.04 rows remain untested.
