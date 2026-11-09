# GNOMAD

**GNOMAD** is short for **GNOMAD’s Not On My Actual Desk**. It is a mobile-first way to use your own Ubuntu desktop from an iPhone: a native SwiftUI shell, an RDP desktop fallback, and an optional Ubuntu companion for app discovery, launching, files, terminal, and session capability reporting.

GNOMAD is **not** an Ubuntu emulator, an Ubuntu Touch replacement, or a promise that arbitrary Linux desktop apps magically become responsive mobile apps. The MVP proves a narrower promise: one Ubuntu computer should be easier to use from an iPhone than it is through a generic RDP client.

The GNOMAD host companion is `gnomadd`; the Debian package is `gnomad-host`, and the host CLI command is `gnomad`. See the [App Store listing draft](docs/app-store-listing.md); it is not a published listing.

## Get started

### 1. Install the iPhone app

Install **GNOMAD** on your iPhone. It isn't on the App Store yet (see [`docs/app-store-listing.md`](docs/app-store-listing.md) for current status) — for now it's installed directly per device.

### 2. Install the host companion on Ubuntu

On the Ubuntu computer you want to reach, run:

```bash
curl -fsSL https://github.com/bud-diaz/paper-packs/releases/download/gnomad/install.sh | bash
```

This downloads and installs the `gnomad-host` package, starts the `gnomadd` companion service, and prints a one-time pairing code — three steps in one. It targets amd64 Ubuntu/Debian with GNOME and systemd; see [Host package requirements and limits](#host-package-requirements-and-limits-gnomad-host-deb) below for the full constraints, or [Manual installation](#manual-installation) if you'd rather not run a remote script.

Basic RDP access works without the companion too — install it only if you also want native host apps, Files, and Terminal from the phone.

### Install the host companion on Windows

On a Windows 10 22H2 or Windows 11 x64 PC (including Home), open PowerShell and review the installer before running it:

```powershell
irm https://github.com/bud-diaz/paper-packs/releases/download/gnomad/install.ps1 | iex
```

The installer verifies the MSI's SHA-256 sidecar, installs GNOMAD Host, starts the per-user logon task, and prints a one-time pairing code. Keep the iPhone and PC on the same trusted LAN or a VPN you manage; do not expose the companion or RDP directly to the public internet. Windows GNOMAD mirrors the signed-in desktop and cannot interact with UAC, the lock screen, or Ctrl+Alt+Del. See [Windows host details and limitations](docs/windows-host.md) before installing.

### 3. Pair your phone with the host

1. Keep the iPhone and host on the same LAN or a VPN you manage (e.g. Tailscale). **Never** expose raw RDP or the companion to the public internet.
2. In GNOMAD, save the host profile and connect to its RDP desktop using the host's RDP credentials.
3. If you installed the companion, enter the code the one-liner above printed (plus the host URL, if prompted) in GNOMAD's host-pairing screen. The code expires after five minutes or first use.

If you need a new code later — a different device, or the first one expired — run `gnomad pair` on the host again. This only issues a new *pending* code; it doesn't invalidate an already-paired device's token until that new code is actually used to complete a fresh pairing, so existing pairings keep working across a `gnomad pair` run or even a host reboot.  See [pairing and security notes](docs/security.md) for the full authentication and network model.

### Manual installation

If you'd rather not run a remote script, or the host has no internet access to GitHub:

1. Download `gnomad-host_amd64.deb` from the [GNOMAD release on paper-packs](https://github.com/bud-diaz/paper-packs/releases/tag/gnomad).
2. `sudo apt-get install ./gnomad-host_amd64.deb` (resolves its one real dependency, `libc6`).
3. Log out and back in, or run `systemctl --user start gnomadd` in your current session.
4. Continue from step 3 above (`gnomad pair`, then enter the code in the app).

### Optional Phone Display dock placement

The `gnomad-host` package also ships a GNOMAD-owned GNOME Shell extension that can correct **new** windows opened from Ubuntu Dock icons to the monitor whose dock was tapped while an extended `Meta-0` phone display is connected. After installing/upgrading, log out and back in to make the extension discoverable; `gnomadd` then enables it automatically the first time it sees it, so no manual step is needed. `gnomad dock-placement status` checks it; `gnomad dock-placement disable` turns it off (and `gnomadd` will never re-enable it once you've disabled it yourself). It does not alter GNOME global placement, and it is best-effort rather than guaranteed launch-origin tracking. See [scope, safety limits and validation](docs/dock-relative-placement.md).

### Desktop client (personal build)

GNOMAD also runs from a Windows or Linux desktop via a Tauri (Rust + web UI) client in
`apps/desktop/`, talking to the same `gnomadd` companion API as the iPhone app: machine
pairing, apps grid, files, terminal, and an embedded RDP Desktop view. This is a
**personal build, not a distributed release** — no installer download, no auto-update;
you build it yourself with `cargo tauri build`. See [apps/desktop/README.md](apps/desktop/README.md)
for build steps and [docs/GNOMADesktop.md](docs/GNOMADesktop.md) for the design.

## Host package requirements and limits (`gnomad-host` .deb)

- amd64 only. Targets Ubuntu with GNOME on Wayland and GNOME Remote Desktop; needs a systemd user session. Other desktops and ARM hosts are not supported.
- `gnomadd` listens on `0.0.0.0:8765` so the iPhone can pair over your LAN/VPN (change `GNOMAD_BIND` in `/etc/gnomad/gnomad.env`). It is bearer-token gated and the package never opens a firewall port.
- One active desktop user at a time; a second simultaneous graphical session cannot bind the same port.
- Keep raw RDP (3389) on your LAN or a VPN such as Tailscale. The app refuses other hosts unless you turn on "Allow connecting outside LAN/VPN" for that machine.
- License: see `LICENSE` and `THIRD-PARTY-NOTICES.md` (installed under `/usr/share/doc/gnomad-host/`).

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
3. **Host companion (`gnomadd`)** — authenticated local service for enhanced capabilities.

Basic RDP must remain useful without `gnomadd`. Companion features must degrade honestly when unavailable.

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
