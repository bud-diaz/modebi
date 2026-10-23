# GNOMAD for Windows hosts: plan

> **Phases 2–4 are superseded** by `docs/2026-10-23-gnomad-finish-plan.md` (Phases D and E there), which also folds in the modebi scrub. Phases 0–1b remain as history; `HANDOFF-windows.md` tracks their current state.

## Context

GNOMAD today assumes the host is Ubuntu + GNOME. The goal is to let a Windows PC be the host with the same promise: "my desktop, easier from my iPhone than a generic RDP client". **It is possible, and most of the work is already done:**

- **The Desktop tab already speaks Windows's native protocol.** The iOS app uses FreeRDP with NLA. Windows Pro, Enterprise and Education include an RDP server on 3389, which is `HostProfile.rdpPort`'s default. So "Desktop" probably works against Windows Pro today with no code changes. We still need to test that on a real device.
- **The companion (`host/modebid`) is Rust**, and its main dependencies (axum, tokio, portable-pty) all run on Windows. portable-pty uses ConPTY on Windows. What ties it to Linux is a small set of seams: the Unix control socket, `os::unix` permissions, `gtk-launch`, `.desktop` discovery, and GNOME-only display, dock and geometry code.
- **The real blocker is Windows Home, and it's first-class here.** Home has no built-in RDP server, and patching Microsoft's back in (RDP Wrapper) breaks the license. So **GNOMAD brings its own**: on Windows, `modebid` hosts a small RDP server built on **IronRDP** (Devolutions' Rust RDP stack, MIT/Apache). It captures the screen, injects touch/keyboard as `SendInput`, and serves it to the *existing* FreeRDP client on the phone. That means **no new transport on iOS**. It works the same on Home and Pro, and it *mirrors* the live console session the way GNOME Remote Desktop does on Ubuntu, so the product feels the same on both OSes. Pro users can still pick the built-in Windows RDP instead.

Intended outcome: one GNOMAD iPhone app that pairs with either an Ubuntu host (`modebi-host.deb`) or **any** Windows 10/11 PC, Home included, through a new `GNOMAD Host` Windows installer, with honest capability reporting for each.

## Phase 0: Prove the Desktop tab against Windows (no code)

1. On a Windows 11 Pro machine, enable Remote Desktop and connect from the existing iPhone build.
2. Record the results as new rows in `docs/host-compatibility-matrix.md`, with the same columns. Check:
   - NLA + certificate prompt (Windows uses a self-signed cert, and the existing trust gate should handle it)
   - input
   - rotation scale-to-fit
   - background/reconnect
   - clipboard
   - whether DISP dynamic resize works. Windows supports it natively, which could later make Phone Display mode simpler than it is on GNOME.
3. Known Windows gotchas to document in a new `docs/windows-host.md`:
   - **RDP locks the local console.** Client SKUs allow one session, so this is "takeover", not mirrored.
   - **Microsoft-account users** must sign in to RDP with the account password, not the Windows Hello PIN. If "passwordless sign-in" is on, they must turn it off.
   - Port 3389 should stay on LAN or Tailscale only, the same rule as Ubuntu.

Go/no-go gate: if this fails, fix the iOS/FreeRDP side before any companion work.

## Phase 0b: Windows Home desktop spike (critical path, do this first in parallel)

A throwaway `host/gnomad-desktop-spike` binary, tested on **your Home machine**:

1. IronRDP server (`ironrdp-server` crate), listening on TLS port **3390**. That avoids clashing with Pro's own 3389, and it's the same port GNOME Remote Desktop used on potna.
2. Display source: **DXGI Desktop Duplication**, which gives dirty rectangles cheaply, via the `windows` crate. Feed changed regions to IronRDP as bitmap updates.
3. Input sink: IronRDP's keyboard/mouse events → Win32 `SendInput` (scancodes, absolute mouse coordinates, wheel).
4. Connect from the unmodified iPhone app.

Measure:
- the certificate prompt
- latency/fps on LAN
- typing
- clicking and scrolling
- rotation scale-to-fit
- CPU use on the host
- reconnect after backgrounding

**Gate:**
- If it's usable, go ahead with Phase 1b.
- If IronRDP's server side proves too immature (codecs, client compatibility), the fallback is RFB/VNC: a Rust RFB server on the host plus **RoyalVNCKit** (MIT, Swift) as a second implementation of the iOS `RDPClient` boundary. That boundary already exists so the protocol stays out of the UI code. The fallback costs more iOS work, so it only happens if the spike fails.

Known limits to accept for v1 and document:
- **Secure desktop:** UAC prompts, Ctrl+Alt+Del and the lock screen can't be captured or driven by a normal user process. The phone shows a "Waiting on a Windows security prompt on the PC" placeholder. Lifting this later needs a SYSTEM-level helper service, which is what AnyDesk/Parsec do. That's a v2 item.
- **Mirroring:** the PC's own monitor shows the same screen, just like GRD mirrored mode on Ubuntu. Add an optional "blank/lock PC screen when phone disconnects" toggle later.

## Phase 1: Make `modebid` cross-platform (Rust, `host/`)

Pattern: put each Linux-only piece behind a `#[cfg(unix)]` / `#[cfg(windows)]` implementation of the trait or enum that already exists. The HTTP API and the router in `host/modebid/src/lib.rs` don't change.

| Module | Linux today | Windows implementation |
| --- | --- | --- |
| `pairing.rs` + `modebi-cli/src/main.rs` control channel | `tokio::net::UnixListener` | `tokio::net::windows::named_pipe` (`\\.\pipe\gnomad-<user>`), with a pipe security descriptor that only the current user can access |
| `main.rs` `state_dir` / `control_socket_path` | `XDG_STATE_HOME`, `~/.local/state/modebi` | `%LOCALAPPDATA%\GNOMAD\` |
| `pairing.rs`, `geometry.rs`, `display.rs` file perms (`os::unix::fs::PermissionsExt`, mode 0600) | chmod | Move behind a `secure_write()` helper. On Windows, use the default ACL that `%LOCALAPPDATA%` already inherits (user-only) |
| `apps.rs` discovery | `.desktop` files | New `apps_windows.rs`: enumerate `Get-StartApps`-equivalent entries, both Start Menu `.lnk` files under `%ProgramData%` and `%APPDATA%\Microsoft\Windows\Start Menu\Programs` and Store/UWP apps via `shell:AppsFolder`. Keep the existing `DesktopApp` struct: `id` = AppUserModelID, validated with an allowlist like `is_safe_desktop_id` |
| `launch.rs` | `GtkLaunchBackend` | New `ShellLaunchBackend`: `explorer.exe shell:AppsFolder\<AUMID>`. It only launches an ID that came out of discovery, like today's allowlist. It implements the existing `LaunchBackend` trait |
| `terminal.rs` | PTY + `$SHELL` | Same portable-pty code (ConPTY). Shell = `pwsh.exe` if present, else `powershell.exe`. Keep the host-control acknowledgement |
| `files.rs` | home-rooted, skips dotfiles | Root = `%USERPROFILE%`. Also skip entries with the hidden/system attribute. The path traversal checks already use `Path` components and are portable |
| `display.rs`, `geometry.rs`, `dock_placement.rs` | gsettings / GNOME Shell | Compile them out on Windows, and have `capabilities` report `displayMode: unsupported` with an honest reason (like `session.rs` does) |
| `main.rs` dock-placement startup task | spawned | `#[cfg(unix)]` only |

API addition (backward compatible): add `"platform": "linux" | "windows"` to `GET /v1/health` and `/v1/capabilities`, and update `shared/api/modebi-openapi.yaml`.

Test changes:
- Existing tests under `host/modebid/tests/` that touch Unix sockets or perms get `#[cfg(unix)]`.
- Add Windows equivalents for discovery (with fixture `.lnk` data or an injected source), launch (fake backend, as the tests already do) and the named pipe round-trip.

## Phase 1b: GNOMAD Desktop server inside `modebid` (Windows)

Promote the spike into a `desktop_server` module, compiled only on Windows. It's a new capability, `desktopServer: supported`:

- **Credentials:** no Windows password is needed, which also avoids the Microsoft-account/Hello PIN problem entirely.
  - During `/v1/pair`, the host generates a **per-device RDP username/password** and returns it to the phone along with the bearer token.
  - The phone stores it in the Keychain like the existing RDP credentials.
  - IronRDP's server checks it.
  - Re-pairing rotates it.
- **TLS:** a self-signed cert is generated on first run and stored under `%LOCALAPPDATA%\GNOMAD\`. Its fingerprint is returned at pairing, so the phone can pin it and skip the "unknown certificate" prompt for GNOMAD-served hosts. Make that small iOS change in Phase 3.
- **Performance path:**
  - v1: bitmap/RemoteFX updates from DXGI dirty rects.
  - v1.x: add H.264 (RDPGFX AVC420) via Media Foundation's hardware encoder, if the IronRDP server supports it by then.
- **Resolution:** start at the native desktop size with scale-to-fit, which the phone already does. Portrait "Phone Display" on Windows (a virtual monitor via an Indirect Display driver) is a v2 item.
- **Coexistence:**
  - On Pro with Microsoft RDP enabled, the setup screen offers both choices, with GNOMAD's server as the default because it mirrors instead of locking the console.
  - Only one phone connects at a time, matching the Ubuntu one-session rule.
- **Bind:** use the same LAN/VPN rules and `MODEBID_BIND`-style override as 8765. The Windows firewall rule in Phase 2 also covers 3390.

## Phase 2: Windows packaging and install

- **Run model:** a per-user **logon Scheduled Task** (or HKCU `Run` key), *not* a Windows Service. Services run in Session 0 and can't launch GUI apps into the user's desktop. This mirrors the `systemd --user` model.
- **Installer:**
  - A WiX MSI built with `cargo wix`, installed under `%ProgramFiles%\GNOMAD\`. It ships `modebid.exe` plus the CLI as both `gnomad.exe` and `modebi.exe`, matching the Debian package's alias.
  - A PowerShell one-liner that mirrors `install.sh`, hosted next to the `.deb` in the paper-packs `gnomad` release: `irm https://github.com/bud-diaz/paper-packs/releases/download/gnomad/install.ps1 | iex`. It downloads the MSI, verifies a `.sha256`, installs, starts the task, and runs `gnomad pair`.
- **Firewall:** Windows blocks inbound 8765/3390 by default, unlike Ubuntu, where ufw is usually off. The Debian package deliberately never opens a port. For Windows, the installer adds **one rule: TCP 8765 + 3390, Private profile only, LocalSubnet only**, says so plainly, and the uninstaller removes it. (Decision for you to confirm; see open questions.)
- **Code signing:** an unsigned MSI triggers SmartScreen. Start unsigned with documented "More info → Run anyway" steps, and budget for an Authenticode cert, or Azure Trusted Signing (cheaper), before a public launch.
- **CI:** add `.github/workflows/host-windows.yml` on `windows-latest`. It runs `cargo test --workspace`, builds the release MSI, and uploads it as an artifact. Add a matching Linux job if there isn't one.

## Phase 3: iOS app awareness (`apps/ios`)

- `ModebiCore`: decode the new `platform` field (optional, default `linux` for older hosts) into the host model. `HostProfile` (`ModebiCore/Sources/ModebiCore/Models/HostProfile.swift`) gets an optional `hostPlatform`.
- Copy: about 12 `ModebiUI` sources hard-code "Ubuntu", for example `HostSetupView`, `PairHostView`, `SetupScreen`, `MachinesScreen` and `TerminalView`. Route them through one platform-aware string helper ("your Ubuntu PC" / "your Windows PC"). The setup flow gets a host-type picker that shows the right install command (bash vs PowerShell) and the right RDP instructions (GRD vs "Settings → System → Remote Desktop").
- Home grid icons: Windows apps have no freedesktop icon names. v1 uses the existing generic fallback tile. A later step adds `GET /v1/apps/:id/icon`, which serves a PNG extracted on the host.
- When `desktopServer` is supported, pairing fills in the RDP profile automatically: port 3390, the generated credentials and the pinned certificate fingerprint. For a Home user, setup is just "run the installer, type the code".
- Hide the Phone Display / display-mode controls when the capability says `unsupported`. The app should already be doing this, so check it.
- Themes: "Ubuntu Classic" stays as is. Optionally add a "Windows" theme later, which is cosmetic only.

## Phase 4: Docs and launch

- `README.md`: rename "Install the host companion on Ubuntu" to "on your computer", with Ubuntu and Windows tabs. Update "Host package requirements" to cover both.
- New `docs/windows-host.md`, with requirements:
  - Windows 10 22H2 or Windows 11
  - x64 first; ARM64 is a follow-up, since Rust cross-compiles easily
  - **any edition, Home included**
  - the secure-desktop limit
  - the optional Pro built-in RDP path and its gotchas from Phase 0
- `THIRD-PARTY-NOTICES.md`: add IronRDP and the `windows` crate (both MIT/Apache).
- `docs/security.md`: add the named pipe ACL, the firewall rule scope and the per-user task model.
- `docs/app-store-listing.md`: update the copy to "your own Ubuntu or Windows PC".

## Critical files

- `host/modebid/src/{main.rs, pairing.rs, apps.rs, launch.rs, terminal.rs, files.rs, lib.rs}`
- `host/modebi-cli/src/main.rs`
- New `host/modebid/src/desktop_server/` (Windows-only: IronRDP server + DXGI capture + SendInput)
- `host/modebid/Cargo.toml`: Windows-only deps, including `ironrdp-server` under `[target.'cfg(windows)'.dependencies]`, such as `windows`/`windows-sys` for shell and pipe ACLs
- `shared/api/modebi-openapi.yaml`
- New: `host/packaging/windows/` (WiX source, `install.ps1`), `.github/workflows/host-windows.yml`, `docs/windows-host.md`
- `apps/ios/ModebiCore/Sources/ModebiCore/Models/HostProfile.swift`, plus the `ModebiUI` setup and pairing views

## Verification

1. Phase 0b: an iPhone → **Windows 11 Home** session through GNOMAD's own server: fps/latency, typing, clicking, scrolling and CPU, recorded in the compatibility matrix. Phase 0: the same checks against Pro's built-in RDP, if a Pro box is available.
2. `cargo test --workspace` passes on Linux (no regressions) and on `windows-latest` CI.
3. On a real Windows box:
   - install the MSI, then `gnomad pair`
   - pair from the phone
   - check that `/v1/capabilities` reports `platform: windows`, `appLaunch: supported`, `terminal: supported` and `files: read_only`
   - launch Notepad and a Store app (Calculator) from the Home grid, and confirm they appear in the Desktop tab
   - open a terminal and run `whoami`
   - browse `Documents`
4. Reboot the Windows box and confirm the logon task restarts `modebid` and the existing pairing still works.
5. Re-run the Ubuntu path (`python3 scripts/validate_structure.py`, existing script tests) to confirm nothing regressed.

## Open decisions (defaults assumed above)

- Firewall: auto-add a Private + LocalSubnet rule (assumed) vs. tell the user to allow the prompt.
- Windows Home: **fully supported** through GNOMAD's own IronRDP-based server (decided). VNC with RoyalVNCKit is the fallback only if the spike fails.
- Code signing: ship unsigned for the beta (assumed) vs. buy a cert first.
