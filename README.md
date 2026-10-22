# GNOMAD

**GNOMAD** is short for **GNOMAD’s Not On My Actual Desk**. It is a mobile-first way to use your own Ubuntu desktop from an iPhone: a native SwiftUI shell, an RDP desktop fallback, and an optional Ubuntu companion for app discovery, launching, files, terminal, and session capability reporting.

GNOMAD is **not** an Ubuntu emulator, an Ubuntu Touch replacement, or a promise that arbitrary Linux desktop apps magically become responsive mobile apps. The MVP proves a narrower promise: one Ubuntu computer should be easier to use from an iPhone than it is through a generic RDP client.

The GNOMAD name is public-facing. Internal and compatibility names remain intentionally unchanged: the Ubuntu daemon is `modebid`, the Debian package is `modebi-host`, and the existing host CLI is `modebi`. The documented `gnomad` command is an additional spelling for the same host CLI, not a separate service. See the [App Store listing draft](docs/app-store-listing.md); it is not a published listing.

## Pair with your Ubuntu host

1. On your own Ubuntu computer, configure RDP and install the `modebi-host` companion package if you want native host apps, Files, and Terminal. Check that the `modebid` user service is running. Basic RDP works without the companion.
2. Keep the iPhone and host on the same LAN or a user-managed VPN. Do **not** expose raw RDP or the companion to the public internet. In GNOMAD, save the host profile and connect to its RDP desktop using the host's RDP credentials.
3. On the Ubuntu host, as the desktop user running `modebid`, issue a one-time code:

   ```bash
   gnomad pair
   ```

4. In GNOMAD's host-pairing screen, enter the code and use the host URL printed by the command if prompted. The code expires after five minutes or first use. Pairing again replaces the single active companion token, so the previously paired device may need to pair again.

`modebi pair` remains a working compatibility alias using the same daemon and control socket. If your installed package predates the GNOMAD CLI addition and `gnomad` is unavailable, use `modebi pair` until it is updated. The host companion and RDP have separate credentials. See [pairing and security notes](docs/security.md) for the authentication and network model.

### Optional Phone Display dock placement

The `modebi-host` package also ships a GNOMAD-owned GNOME Shell extension that can correct **new** windows opened from Ubuntu Dock icons to the monitor whose dock was tapped while an extended `Meta-0` phone display is connected. After installing/upgrading, log out and back in to make the extension discoverable; `modebid` then enables it automatically the first time it sees it, so no manual step is needed. `gnomad dock-placement status` checks it; `gnomad dock-placement disable` turns it off (and `modebid` will never re-enable it once you've disabled it yourself). It does not alter GNOME global placement, and it is best-effort rather than guaranteed launch-origin tracking. See [scope, safety limits and validation](docs/dock-relative-placement.md).

## Host package requirements and limits (`modebi-host` .deb)

- amd64 only. Targets Ubuntu with GNOME on Wayland and GNOME Remote Desktop; needs a systemd user session. Other desktops and ARM hosts are not supported.
- `modebid` listens on `0.0.0.0:8765` so the iPhone can pair over your LAN/VPN (change `MODEBID_BIND` in `/etc/modebi/modebid.env`). It is bearer-token gated and the package never opens a firewall port.
- One active desktop user at a time; a second simultaneous graphical session cannot bind the same port.
- Keep raw RDP (3389) on your LAN or a VPN such as Tailscale. The app refuses other hosts unless you turn on "Allow connecting outside LAN/VPN" for that machine.
- License: see `LICENSE` and `THIRD-PARTY-NOTICES.md` (installed under `/usr/share/doc/modebi-host/`).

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

GNOMAD has three independent seams:

1. **Native iOS shell** — SwiftUI navigation, host setup, Home, Desktop container, Files, Terminal, Settings.
2. **RDP transport** — protocol-backed adapter so the library choice does not leak into UI code.
3. **Host companion (`modebid`)** — authenticated local service for enhanced capabilities.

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
