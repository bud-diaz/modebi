# GNOMAD for Windows: handoff

This file covers the work to make a Windows PC, **including Windows Home**, a GNOMAD host. It continues a planning session from 2026-10-23 that ran in a Linux cloud container, which had no Windows machine. The next session runs on Bud's own Windows machine (Windows Home), with Claude Code working locally.

Branch: `claude/gnomad-windows-support-7a0obw`. Keep Windows work on this branch until Bud says otherwise.

The original plan is `docs/2026-10-23-gnomad-windows-host-plan.md`; this file supersedes it where they differ.

Read `README.md`, `docs/architecture.md` and `docs/host-compatibility-matrix.md` first. The main `HANDOFF.md` is the history of the Ubuntu/iOS work; it's large, so search it rather than reading all of it.

## Status at handoff

- **Step 1 passed the gate (usable)** on 2026-10-23: NLA, the certificate gate, typing, rotation and reconnect work from the unmodified phone app. One-finger touch scrolling needed RDPEI; a prototype is in the spike and verified on this PC, but **not yet on the phone**.
- **Step 2 parts A–E are done and pushed** (commit `2f46832`; A/B by Claude, C/D/E by Codex), merged to `main` via PR #6.
- **Step 2 part F is done** (2026-10-23, this session): the spike is promoted into `host/modebid/src/desktop_server/`. `desktopServer` reports real status now, not a hardcoded `unsupported`. See the dated log entry below for the full account, including a real Unix-only bug fix and a real Send/`tokio::spawn` bug fix found along the way.
- Bud approved the direction. Bud explicitly asked that **Windows Home is not left out**, which is why GNOMAD ships its own desktop server (see "Key decisions").
- Verified by this session: `cargo test --workspace` and `python3 scripts/validate_structure.py` green on both potna (Linux) and the Windows laptop (via direct SSH access, not by asking Bud to run commands).
- **Not yet verified: `desktopServer: supported` and a real iPhone connection against the new production listener.** Both require an interactive Windows desktop session, which this session's SSH access doesn't have (DXGI Desktop Duplication needs one; confirmed, not assumed -- see the log entry). Bud is the next step:
  1. Run `modebid.exe` directly at his own desktop (not over SSH, and not through `cargo test`), `gnomad pair`, and check `/v1/capabilities` reports `desktopServer: supported`.
  2. Point the phone at the new listener (port 3390, the generated credentials from `/v1/pair`) and re-run the Step 1 checks (click, type, touch, rotate, reconnect) against the real production code path, not the old spike binary.
  3. Add the dated compatibility-matrix row only once that real device test happens.
- Still ahead, out of scope for this pass per Bud's decision: Step 3 (iPhone app awareness of `desktopServer`/credentials, built on potna) and Step 4 (packaging/CI/docs, which also has two "Bud to confirm" open decisions: the firewall rule and code signing).

## Why this is feasible

- **The iPhone app already speaks RDP**, Windows' native remote-desktop protocol. It uses FreeRDP with NLA, `HostProfile.rdpPort` defaults to 3389, and the user can change the port.
- **The host companion `host/modebid` is Rust.** Its main dependencies (axum, tokio, portable-pty) run on Windows, and portable-pty uses ConPTY there. What ties it to Linux is a short, known list of seams (see Step 2).
- **Windows Home has no RDP server.** Patching Microsoft's in (RDP Wrapper) breaks the license, so we won't do that. GNOMAD brings its own RDP server instead (Step 1).

## Key decisions

| Decision | Status |
| --- | --- |
| Windows Home is fully supported, through a GNOMAD-owned RDP server inside `modebid` built on **IronRDP** (Devolutions' Rust RDP stack, MIT/Apache) | **Decided by Bud** |
| The phone keeps its existing FreeRDP client, with no new transport on iOS. Fallback only if the spike fails: an RFB/VNC server on the host plus RoyalVNCKit (MIT, Swift) as a second implementation of the iOS `RDPClient` boundary | Decided (fallback is conditional) |
| GNOMAD's server **mirrors** the live console session, like GNOME Remote Desktop on Ubuntu. Pro users may still choose Microsoft's built-in RDP, which locks the PC screen instead | Decided |
| The companion runs as a **per-user logon Scheduled Task**, not a Windows Service. Services live in Session 0 and can't capture or launch into the user's desktop | Decided |
| The installer adds one firewall rule: TCP 8765 + 3390, Private profile, LocalSubnet only, removed on uninstall | **Open, Bud to confirm.** It breaks the Ubuntu package's "never opens a port" stance, but Windows blocks inbound by default |
| Ship unsigned for the beta (SmartScreen "More info → Run anyway"), then buy Authenticode or Azure Trusted Signing before a public launch | **Open, Bud to confirm** |

## Step 1: Windows Home desktop spike (do this first)

**Goal:** answer "Can a small Rust program on Windows Home serve this desktop to the unmodified GNOMAD iPhone app well enough to use?"

### Machine setup

1. Install Git, then the Rust toolchain via `rustup`, using the default `x86_64-pc-windows-msvc` target.
2. Install the Visual Studio Build Tools with the "Desktop development with C++" workload, which the MSVC linker needs.
3. Clone the repo and check out `claude/gnomad-windows-support-7a0obw`.
4. Note the Windows edition and build (`winver`) and the PC's LAN IP (`ipconfig`). Record them in the results.

### Build it

Create a throwaway crate, `host/gnomad-desktop-spike`. Leave it out of the `host/Cargo.toml` workspace members so it can't break the Linux build.

1. **Server:** use the `ironrdp-server` crate (check crates.io for the current version and its examples).
   - Listen with TLS on `0.0.0.0:3390`, using a self-signed cert generated at startup (for example with `rcgen`).
   - Read a single test username and password from environment variables. Never hard-code a real Windows password.
   - Confirm from the crate's source or docs which security modes it supports (TLS-only vs CredSSP/NLA). The iPhone app connects with NLA today; if the server can't do NLA, record that, because it affects Step 3.
2. **Display:** use DXGI Desktop Duplication via the `windows` crate (`IDXGIOutputDuplication`).
   - Turn its dirty rectangles into IronRDP's display updates (bitmap first; skip codecs and H.264 for the spike).
   - Report the native desktop size.
3. **Input:** map IronRDP's keyboard and mouse events to Win32 `SendInput`, covering:
   - scancodes, including extended keys
   - absolute mouse moves, normalised to the 0–65535 virtual-desk range
   - buttons
   - wheel
4. **Firewall:** for the spike only, Bud allows the Windows Firewall prompt on Private networks, or adds a temporary inbound rule for TCP 3390. Remove it afterwards.

### Test from the iPhone

1. On the phone, edit or add a host profile using the Windows PC's LAN IP, port **3390** and the test credentials.
   - The phone app is built and installed from the Ubuntu box (potna) with `scripts/linux-cross/assemble-modebi-app.sh` + `xtool`. Windows can't build it, and the spike shouldn't need a new phone build.
   - If the app turns out to hard-code anything that blocks this, write it down rather than working around it on Windows.
2. Measure and record:
   - the certificate prompt (the unknown-certificate gate should appear; trust it)
   - whether NLA works
   - time to first frame
   - how smooth it feels: fps/latency on LAN while dragging a window and scrolling a browser
   - typing, including Shift, Ctrl and Backspace
   - click, right-click and scroll accuracy
   - rotation scale-to-fit
   - background → foreground reconnect
   - host CPU % in Task Manager while idle and while busy
3. Also check what happens on a UAC prompt and on the lock screen (Win+L). The expected result is that the phone freezes or goes black, because a user process can't capture the secure desktop. Record what actually happens.

### Gate

- **Usable** (smooth enough for clicking and typing): go to Step 2 and Step 3.
- **Not usable because of IronRDP's server side** (missing features, FreeRDP incompatibility, unfixable performance): write down exactly why, then stop and ask Bud before switching to the VNC fallback. The fallback costs more iOS work.

### Record results

- Add a dated row to `docs/host-compatibility-matrix.md`, in the same table format and wording discipline as the existing rows. Say "verified" only for what was actually observed.
- Add a dated entry at the top of this file (newest first, like `HANDOFF.md`).

## Step 2: Make `modebid` cross-platform

Put each Linux-only piece behind `#[cfg(unix)]` / `#[cfg(windows)]` implementations of the trait or enum that already exists. The HTTP API and the router in `host/modebid/src/lib.rs` don't change.

| Where | Linux today | Windows plan |
| --- | --- | --- |
| `pairing.rs` (`bind_control_socket`, `serve_control`) + `host/modebi-cli/src/main.rs` | Unix socket via `tokio::net::UnixListener` / `std::os::unix::net::UnixStream` | `tokio::net::windows::named_pipe`, `\\.\pipe\gnomad-<user>`, with a security descriptor that only the current user can access |
| `main.rs` `state_dir()` / `control_socket_path()` | `XDG_STATE_HOME` / `~/.local/state/modebi`, `XDG_RUNTIME_DIR` | `%LOCALAPPDATA%\GNOMAD\` |
| `os::unix::fs::{PermissionsExt, OpenOptionsExt}` in `pairing.rs`, `geometry.rs`, `display.rs`, `launch.rs`, `terminal.rs` | chmod 0600 / executable checks | A small `secure_write()` helper. On Windows, rely on the user-only ACL that `%LOCALAPPDATA%` already inherits. Executable lookup checks `PATHEXT` |
| `apps.rs` (`default_application_dirs`, `discover_apps`) | `.desktop` files | New Windows discovery covering Start Menu `.lnk` files in `%ProgramData%` and `%APPDATA%\Microsoft\Windows\Start Menu\Programs`, plus Store apps via `shell:AppsFolder`. Keep the `DesktopApp` struct; `id` = AppUserModelID, checked by an allowlist like `is_safe_desktop_id` |
| `launch.rs` `GtkLaunchBackend` | `gtk-launch <id>` | `ShellLaunchBackend` implementing the existing `LaunchBackend` trait: `explorer.exe shell:AppsFolder\<AUMID>`, only for IDs that came out of discovery |
| `terminal.rs` | portable-pty + `$SHELL` | The same portable-pty code (ConPTY). Shell = `pwsh.exe` if present, else `powershell.exe`. Keep the host-control acknowledgement |
| `files.rs` | home-rooted, skips dotfiles | Root `%USERPROFILE%`. Also skip entries with the hidden/system attribute. Re-check the traversal guards against `\`, drive letters, UNC and `\\?\` paths |
| `display.rs`, `geometry.rs`, `dock_placement.rs`, and the dock-placement task in `main.rs` | gsettings / GNOME Shell | `#[cfg(unix)]` only. On Windows, `capabilities` reports `displayMode: unsupported` with an honest reason, like `session.rs` does |
| `/v1/health`, `/v1/capabilities` + `shared/api/modebi-openapi.yaml` | n/a | Add `platform: "linux" \| "windows"` and `desktopServer: supported \| unsupported`. Both are additive and optional for older clients |

Then promote the spike into a Windows-only `host/modebid/src/desktop_server/` module:
- **Credentials:** `/v1/pair` returns a per-device RDP username and password, generated by the host and rotated on re-pair, plus the server's TLS certificate fingerprint. No Windows account password is needed, which also avoids the problem of Microsoft-account users who only have a Hello PIN.
- **TLS:** the self-signed cert persists under `%LOCALAPPDATA%\GNOMAD\`.
- **Sessions:** one phone at a time.
- **Bind:** binding follows `MODEBID_BIND`-style configuration, with the same LAN/VPN-only stance as `docs/security.md`.

Windows-only dependencies go under `[target.'cfg(windows)'.dependencies]` in `host/modebid/Cargo.toml`.

### Tests

- Existing tests under `host/modebid/tests/` that use Unix sockets or perms get `#[cfg(unix)]`. Add Windows equivalents for:
  - discovery (inject the source or use fixtures)
  - launch (a fake backend, as the tests already do)
  - the named-pipe pairing round trip
- **`cargo test --workspace` must still pass on Linux.** The Windows session can't run the Linux tests, so keep `cfg` gates tight and say in the handoff entry that Linux needs re-running on potna or in CI.

## Step 3: iPhone app (must be built on the Ubuntu box, not Windows)

- `ModebiCore`: decode the optional `platform` (default `linux`) and `desktopServer` fields, and add an optional `hostPlatform` to `apps/ios/ModebiCore/Sources/ModebiCore/Models/HostProfile.swift`.
- When `desktopServer` is supported, pairing fills in the RDP profile: port 3390, the generated credentials stored in the Keychain, and the pinned certificate fingerprint. For a Home user, setup becomes "run the installer, type the code".
- About 12 `ModebiUI` sources hard-code "Ubuntu" (for example `HostSetupView`, `PairHostView`, `SetupScreen`, `MachinesScreen`, `TerminalView`).
  - Route that wording through one platform-aware helper.
  - Add a host-type picker to setup that shows the right install command: bash for Ubuntu, PowerShell for Windows.
- Windows apps have no freedesktop icon names, so use the generic fallback tile for now. Later, add `GET /v1/apps/:id/icon`.
- The Windows session can write and unit-reason about this code but cannot compile it. Leave it clearly marked "not built" for potna.

## Step 4: Packaging, CI, docs

- **Installer:**
  - A WiX MSI (`cargo wix`) into `%ProgramFiles%\GNOMAD\`, shipping `modebid.exe` plus the CLI as `gnomad.exe` only. Windows has no legacy installs, so there's no `modebi.exe` alias.
  - It registers the per-user logon Scheduled Task and adds the firewall rule, subject to Bud's decision.
  - Sources go under `host/packaging/windows/`.
- **One-liner:** `install.ps1`, mirroring `install.sh`: download the MSI, verify `.sha256`, install, start, then `gnomad pair`. It is hosted next to the `.deb` in the `bud-diaz/paper-packs` `gnomad` release: `irm https://github.com/bud-diaz/paper-packs/releases/download/gnomad/install.ps1 | iex`.
- **CI:** `.github/workflows/host-windows.yml` on `windows-latest`: `cargo test --workspace`, then build the MSI as an artifact.
- **Docs:**
  - new `docs/windows-host.md`: requirements (Windows 10 22H2 / 11, x64 first, any edition), the secure-desktop limit, and the optional Pro built-in RDP path with its gotchas (it locks the console; Microsoft accounts need the account password, not the PIN)
  - `README.md` install section for both OSes
  - `docs/security.md`: pipe ACL, firewall scope, task model
  - `THIRD-PARTY-NOTICES.md`: IronRDP, `windows` crate
  - `docs/app-store-listing.md`: "your own Ubuntu or Windows PC"

## Known v1 limits (document; don't hide)

- **Secure desktop:** UAC prompts, Ctrl+Alt+Del and the lock screen can't be captured or driven from a normal user process. The phone should show a "waiting on a Windows security prompt on the PC" state. Fixing this needs a SYSTEM helper service; that's a v2 item.
- **Mirroring:** the PC's own monitor shows everything the phone does.
- **Not in v1:** portrait "Phone Display" (it would need an Indirect Display virtual-monitor driver), H.264 encoding, and ARM64 builds.

## Definition of done (Windows v1)

1. The MSI installs on Windows 11 Home and `gnomad pair` prints a code.
2. The phone pairs, and `/v1/capabilities` shows:
   - `platform: windows`
   - `desktopServer`, `appLaunch` and `terminal`: `supported`
   - `files: read_only`
3. The Desktop tab shows the live Windows desktop with no Windows password entered.
4. Launching Notepad and Calculator from the Home grid makes them appear in the Desktop tab.
5. In the Terminal tab, `whoami` works. Files browses `Documents`.
6. After a reboot, the logon task restarts `modebid` and the existing pairing still works.
7. On potna/CI, the Linux `cargo test --workspace` and `python3 scripts/validate_structure.py` still pass.

## Conventions carried over from this repo

- Never claim support without a tested row in `docs/host-compatibility-matrix.md`. Say exactly what was and wasn't observed.
- Public name GNOMAD. **Everything user-facing says "gnomad"** (Bud, 2026-10-23): CLI name, help text, messages, installer, docs for users. On Windows the CLI is `gnomad.exe` (`host/modebi-cli/src/bin/gnomad.rs`). Internal names (`modebid`, the `modebi-cli` crate, env vars) remain until the repo-wide scrub in `docs/2026-10-23-modebi-scrub-plan.md` is decided.
- Keep raw RDP and the companion on the LAN or a user-managed VPN (Tailscale). Never expose them to the internet.
- Don't push to `main` or open a PR unless Bud asks.

## Log

### 2026-10-23: Step 2 Part F done -- desktop_server promoted into modebid; two real bugs found and fixed; Windows needs an interactive session for desktopServer:supported

Continues the entry below (same session). Part F (promote `host/gnomad-desktop-spike` into `host/modebid/src/desktop_server/`) is done. `cargo test --workspace` is green on both potna (Linux) and the Windows laptop (via direct SSH, not Bud running commands by hand).

**What landed** (`host/modebid/src/desktop_server/{mod,capture,input,rdpei,touch,credentials,tls}.rs`):
- `capture.rs` (DXGI Desktop Duplication), `input.rs` (`SendInput`), `rdpei.rs`/`touch.rs` (MS-RDPEI touch decode + injection) are ported from the spike close to verbatim. `rdpei.rs`/`touch.rs`'s decode/state-machine logic has no Windows dependency and is declared unconditionally in `mod.rs`, so their 12 unit tests run on Linux too (confirmed: they show up in potna's `cargo test` output).
- New `tls.rs`: generates a self-signed RSA cert via `rcgen` **once** and persists it under `%LOCALAPPDATA%\GNOMAD\desktop-server\` (load-if-exists, generate-if-missing) -- unlike the spike, which regenerated a throwaway cert every run. The fingerprint is now stable across restarts, which matters once the phone pins it.
- New `credentials.rs`: per-device RDP username/password, generated and persisted the same way, with a `rotate()` that regenerates and re-persists.
- `mod.rs`'s `DesktopServerService`: the real Windows implementation is behind `#[cfg(windows)]`; a tiny `#[cfg(not(windows))]` stub mirrors the same API (`new`, `enable`, `status`, `pairing_info`, `rotate`) always reporting `unsupported`, matching `display.rs`/`display_windows.rs`'s established file-alias-free precedent (one file, cfg-gated impls, not two files).
- Single-session enforcement: a `ConnectionHandler` (`SingleSessionGuard`) rejects a second connection via `on_accept`/`on_disconnected` -- confirmed this hook exists by reading the vendored `ironrdp-server` source directly (`vendor/ironrdp-server/src/server.rs`), not assumed. The spike had no such guard at all.
- `pairing.rs`'s `PairResponse` gained an optional `desktopServer: { port, username, password, certFingerprint }`, generated/rotated on every successful `/v1/pair` (first pair or re-pair alike) via `lib.rs`'s `pair()` handler calling `state.desktop_server.rotate()`. `shared/api/modebi-openapi.yaml` documents the new `PairDesktopServerResponse` schema, additive per the existing `platform`/`desktopServer` convention.
- Workspace plumbing: `host/gnomad-desktop-spike/vendor/{ironrdp-server,GNOMAD-PATCH.md}` moved to `host/vendor/` (patches apply workspace-wide, so `host/Cargo.toml` now carries `[patch.crates-io] ironrdp-server = { path = "vendor/ironrdp-server" }`). `ironrdp-core`/`-dvc`/`-pdu`/`-server` and `rcgen` turned out to be plain portable crates with no Windows dependency of their own (matching how the spike's own `Cargo.toml` already had them) -- only the `windows` crate itself needed `[target.'cfg(windows)'.dependencies]`, added alongside the existing `windows-sys` used by the pairing named-pipe code. The spike crate itself (and its now-stale `vendor/` copy) was left in place as historical reference rather than deleted; its `Cargo.toml` was repointed at `../vendor/ironrdp-server` so it still builds standalone. A stray copy of the old `host\gnomad-desktop-spike\vendor\ironrdp-server` is also still sitting on the Windows laptop's checkout (the harness declined a recursive remote delete as too destructive to approve unprompted) -- harmless and unreferenced, worth a manual `rmdir` next time someone's at that machine.

**Two real bugs found and fixed, not hypothetical:**
1. **`RdpServer::run()`'s internal display-update trait object isn't `Send`.** Wrapping it in `tokio::spawn` (which requires `Send + 'static`) failed to compile with a multi-page trait-bound error. Fixed by running the listener on its own dedicated OS thread with its own single-threaded Tokio runtime via `block_on` (`DesktopServerService::enable()`), which doesn't require `Send` -- the same reason the original spike's `main()` ran its own whole-process runtime rather than spawning on a shared one. Confirmed by reading `vendor/ironrdp-server/src/server.rs` directly: `run(&mut self)` and `set_credentials(&mut self, ...)` both take `&mut self`, which also settles a design question from the plan: credential rotation on a live server isn't possible through this API at all, so rotation restarts the listener generation (`tokio::sync::Notify`-driven) instead of mutating one in place -- acceptable since only one phone pairs at a time and re-pairing is rare.
2. **`DesktopServerService::start()` (now `new()`/`enable()`) would have made every existing test in this crate race to bind port 3390.** Unlike `DisplayService`/`GeometryService`'s cheap, synchronous `detect()`, the desktop server inherently needs real I/O (DXGI probe, port bind) to know its true status -- but `AppState::new()` is the exact same constructor every test in this crate uses, not a separate production-only path. Fixed by splitting construction into a cheap `DesktopServerService::new()` (no I/O, used by `AppState::new`/`with_launch_service`/`with_services`, so every existing test stays exactly as cheap as before) and an explicit `enable()` that actually starts the real listener -- only `main.rs` calls `enable()`, via a new `AppState::enable_desktop_server()`. This is why none of the pre-existing `desktopServer: "unsupported"` assertions in `tests/pairing.rs` needed to change at all.

**A real environment finding, not a bug:** DXGI Desktop Duplication needs an interactive desktop session. A process started over SSH -- which is how this whole session's Windows verification ran -- doesn't have one: confirmed live, not assumed, via `SetProcessDpiAwarenessContext` returning `Access is denied (0x80070005)` and `capture::primary_output()` failing with "no attached monitor at desktop origin (0,0)". This likely also affects any future headless Windows CI runner for Step 4. The new test (`tests/pairing.rs::windows_desktop_server_pair_response_reflects_real_listener_status`) accepts either outcome by design: it polls `/v1/health` for up to a minute hoping for `supported`, and if that never arrives, it verifies the honest degraded path instead (status stays `unsupported`, `/v1/pair`'s response correctly omits `desktopServer` entirely, nothing crashes) -- it took the degraded path in this SSH session, both branches are real exercised code, not a workaround to make the test pass. **This means `desktopServer: supported` has not actually been observed yet** -- only its absence, handled honestly. Closing that gap needs Bud running `modebid.exe` at his own interactive desktop (see "Status at handoff" above).

**Verified:**
- Linux (potna): `cargo test --workspace` all green (includes the 12 portable `rdpei`/`touch` tests), `python3 scripts/validate_structure.py` → `VALIDATION_OK warnings=0`.
- Windows (laptop, via SSH): `cargo build --workspace` clean, `cargo test --workspace` all green -- 20 lib unit tests (including the same 12 portable tests plus Windows-specific ones), 7 pairing integration tests (including the new desktop-server test, which took the degraded path and still passed), plus files/launch/session/terminal/control suites, all unchanged from before this session except the one new test.

**Not done, explicitly out of scope for this pass (Bud's call):** Step 3 (iOS app awareness of `desktopServer`/credentials) and Step 4 (MSI installer, `install.ps1`, CI workflow, docs -- plus the firewall-rule and code-signing decisions still marked "Bud to confirm"). No commits were made this session (not asked to); all changes are uncommitted on potna, mirrored file-by-file to the Windows laptop via `scp` (GitHub's credential manager doesn't work non-interactively over this SSH session, so `git pull` wasn't an option -- see the entry below for how the initial sync used a `git bundle` instead).

### 2026-10-23: Step 2 Part F started -- Linux re-run found and fixed a real Unix control-socket bug; Windows re-verified against main

Starting Part F (promote the spike into `host/modebid/src/desktop_server/`). Direct SSH access to Bud's Windows laptop (`ssh -i ~/.ssh/id_ed25519_winlaptop 13125@100.117.28.55`) is now available, so Linux (potna) and Windows builds/tests both ran for real this session instead of waiting on Bud to run commands by hand. The laptop's clone already had `cargo`/`rustup`/git; GitHub HTTPS credential-manager auth doesn't work non-interactively over this SSH session, so syncing it to `main` used a `git bundle` transferred over `scp` rather than `git pull`.

- **Closed the handoff's outstanding item #2.** `cargo test --workspace` on potna (Linux, `main`, clean) surfaced a real, deterministic failure never caught before: `tests/control.rs::control_channel_round_trip_issues_a_working_pairing_code` failed every run with `ConnectionReset` on the client's final read, even though the server's JSON response had already been fully delivered.
  - **Root cause** (not the Windows-pipe code, which was already correct and unaffected): `handle_control_connection` in `pairing.rs` stops reading from the client as soon as it either sees a newline or exceeds `MAX_CONTROL_REQUEST`. The test's oversized-request case (`[b'A'; 400]`, no newline) sends more bytes than the server ever reads before it decides "too large," responds, and closes. Closing a Unix domain socket while the kernel still has unread bytes queued on it makes Linux send an abortive reset instead of a clean close -- the client had already read the full, correct "request_too_large" JSON body, but its final `read_to_end` call (waiting for the graceful EOF) got `ECONNRESET` instead. This is a long-standing latent bug (the probe-connection and phantom-connection theories considered first, both ruled out experimentally); it was only ever exercised by this test, which the Part B work that added it could only run on Windows at the time.
  - **Fix** (`host/modebid/src/pairing.rs`, `handle_control_connection`): after the initial read loop, drain and discard any remaining unread bytes (bounded by a 1-second idle timeout per read) before building the response and closing. Found by bisecting with temporary debug instrumentation (removed again before moving on) down to the exact byte-accounting mismatch -- not the probe-connection/phantom-connection theories tried first, both ruled out experimentally. The fix is stable across 5 repeated runs.
  - `cargo test --workspace` now passes cleanly on Linux (all suites), and `python3 scripts/validate_structure.py` reports `VALIDATION_OK warnings=0`.
- **Re-verified Windows against `main` for real** (not just the branch tip): synced the laptop's clone to `main` via the bundle-transfer method above, copied the fixed `pairing.rs` over, and ran `cargo test --workspace` there. All green, including `control_channel_round_trip_issues_a_working_pairing_code` -- confirms the bug above was Unix-only; the named-pipe path never had the "unread data at close" exposure Unix domain sockets do.
- **Phase 1 (workspace plumbing) done:** moved `host/gnomad-desktop-spike/vendor/{ironrdp-server,GNOMAD-PATCH.md}` to `host/vendor/`, added `[patch.crates-io] ironrdp-server = { path = "vendor/ironrdp-server" }` to `host/Cargo.toml` (patches apply workspace-wide). Added `ironrdp-core`/`ironrdp-dvc`/`ironrdp-pdu`/`ironrdp-server`/`rcgen`/`bytes` to `modebid`'s **plain** `[dependencies]` (these are all portable crates with no Windows dependency of their own, matching how the spike's own `Cargo.toml` already had them -- only the `windows` crate itself needed `[target.'cfg(windows)'.dependencies]`, alongside the existing `windows-sys` used by the pairing named-pipe code). `cargo check --workspace` on potna resolves and compiles clean with the new dependency graph. The spike's own `Cargo.toml`/`vendor` reference was updated to point at `../vendor/ironrdp-server` so it still builds standalone for reference; not deleted yet, pending Part F's own Windows verification.
- **Not done yet:** the `desktop_server` module itself (Phase 2), wiring it into `lib.rs`/`main.rs`/`pairing.rs`/the openapi spec (Phase 3), and its tests (Phase 4) -- in progress, continuing below.
- No commits were made this session (not asked to commit); all changes above are uncommitted working-tree edits on potna, mirrored file-by-file to the Windows laptop's clone over `scp` as needed rather than via git, to avoid the GitHub credential-manager issue noted above.

### 2026-10-23: Windows-facing "modebi" references changed to "gnomad"

At Bud's request, only the Windows side changed now; a repo-wide scrub is planned separately in `docs/2026-10-23-modebi-scrub-plan.md`.
- **CLI binary:** the host CLI now also builds as `gnomad.exe` (`src/bin/gnomad.rs` reuses `src/main.rs` via `include!`). Linux packaging still installs `modebi` plus the `gnomad` wrapper, unchanged.
- **Windows help text:** lists only `gnomad pair`.
- **`gnomad dock-placement` on Windows:** refuses with a clear "Ubuntu hosts only" message.
- **Expired-code message:** the API message the phone shows now says `gnomad pair`. That's correct on Linux too, where the `gnomad` wrapper exists.
- **Verified on Windows:** clean build, `gnomad.exe --help`, `gnomad.exe pair` against a running `modebid.exe`, and `cargo test --workspace` (32 pass).
- Earlier entries that mention `modebi.exe pair` are history from before this change.

### 2026-10-23: Step 2 A–E committed and pushed together; Linux not re-run

Codex finished parts C, D and E in this same checkout. At Bud's request, Step 2 went in as one commit on `claude/gnomad-windows-support-7a0obw` and was pushed to origin:
- `3e94d0c`: the Step 1 spike with RDPEI touch, the vendored `ironrdp-server`, and the compatibility-matrix results.
- `2f46832`: Step 2 A–E plus these docs.

`codex/windows-step2-cde` exists only locally, still at `d1a758c`, and holds nothing extra; it can be deleted.

What Codex's parts added (Windows behind `cfg(windows)`, Linux behind `cfg(unix)`):
- **C, apps and launch** (`apps.rs`, `launch.rs`, `lib.rs`):
  - Windows discovery combines Start Menu `.lnk` names with `shell:AppsFolder` items. The AppsFolder list is read by running `powershell.exe`, behind an injectable source trait for tests.
  - IDs are AppUserModelIDs checked by a Windows `is_safe_desktop_id` allowlist.
  - `ShellLaunchBackend` runs `explorer.exe shell:AppsFolder\<AUMID>` and is picked by `detected_launch_backend()`.
- **D, terminal and files** (`terminal.rs`, `files.rs`):
  - The ConPTY shell is `pwsh` if present, else `powershell`.
  - Files skips entries with the hidden or system attribute.
  - Path guards are tested against `\`, drive-letter, UNC and `\\?\` paths.
- **E, gating and API:**
  - `display.rs` and `geometry.rs` are Unix-only. New `display_windows.rs` and `geometry_windows.rs` stubs report `unsupported` with a reason.
  - The dock-placement code and tests are gated off on Windows.
  - `/v1/health` and `/v1/capabilities` gained `platform` and `desktopServer` (`unsupported` for now), also in `shared/api/modebi-openapi.yaml`.

Verified on Windows 11 Home: `cargo test --workspace` passes all 32 tests. The modebid lib has 8: apps 2, files 2, pipe DACL 1, platform 3; display and geometry unit tests are compiled out on Windows. The integration tests are control 1, files 4, launch 3, pairing 6, session 3 and terminal 3, plus 4 `modebid` binary tests.

Not verified:
- Linux `cargo test --workspace` and `scripts/validate_structure.py`, which need potna or CI.
- Real Windows app discovery and launch against this PC's Start Menu (only fakes were tested).
- The `pwsh`/`powershell` terminal from the phone.
- Files browsing from the phone.

### 2026-10-23: Step 2 parts A and B (state paths, private files, named-pipe control), verified on Windows; Linux not re-run

Codex has parts C, D and E on `codex/windows-step2-cde` (`docs/codex-brief-windows-step2-cde.md`). Part F (the desktop_server module) waits on the RDPEI phone test.

**Part A**
- New `host/modebid/src/platform.rs` with:
  - `create_private_dir`, `private_open_options` and `set_private_file`: 0700/0600 on Unix, no-ops on Windows, where `%LOCALAPPDATA%`'s inherited ACL already restricts access
  - `secure_write`: atomic temp file + fsync + rename
  - `is_executable` and `find_executable`, which use `PATHEXT` on Windows
- `pairing.rs` now saves the token through `secure_write`.
- `display.rs`, `geometry.rs`, `launch.rs` and `terminal.rs` lost their `os::unix` imports. Only the permission and `is_executable` lines changed, to keep merges with Codex small.
- `main.rs` on Windows:
  - home is `USERPROFILE`
  - state is `%LOCALAPPDATA%\GNOMAD`
  - the control channel is `\\.\pipe\gnomad-<USERNAME>`
  - `MODEBID_CONTROL_SOCKET` still overrides the control channel
  - no socket-file cleanup on exit

**Part B**
- `pairing.rs`: Unix keeps its socket. Windows uses a `tokio` named pipe:
  - `first_pipe_instance`, so a second daemon fails with AddrInUse
  - `reject_remote_clients`
  - a protected DACL with one allow ACE for the current user's SID, so the default pipe DACL's Everyone/Anonymous read is gone
  - the next pipe instance is created before a connected one is handed off
- The handler works with any stream type. It reads a request up to a newline, EOF or 256 bytes, and replies with one line of JSON ending in a newline. Named pipes can't half-close, so the newline frames both directions. The Unix client is unaffected.
- `modebi-cli`: a Windows pipe client that retries on `ERROR_PIPE_BUSY` and uses the same pipe name. Its user-facing messages now say "GNOMAD" rather than "modebid".
- At Bud's request the pipe stays per-user (`gnomad-<user>`, since pipe names are machine-wide) and the message text says GNOMAD.

**Verified on Windows 11 Home:**
- `cargo build --workspace` is clean (no warnings).
- 17 tests pass, including:
  - the new `tests/control.rs` round trip: code issued, the code really pairs, unknown command and oversized requests are rejected, a second bind gets AddrInUse
  - `pairing::pipe::tests`, which reads the pipe's real DACL back from the kernel: protected, one ACE, current user only, no WD/AN
  - the `platform` tests
- Real binaries: `modebid.exe` plus `modebi.exe pair` printed a code over `\\.\pipe\gnomad-13125`, and a second `modebid` was refused.

**Not done or not verified:**
- `tests/files.rs` doesn't compile on Windows (`os::unix::fs::symlink`); that's part D.
- The other modebid test targets (apps, launch, terminal and so on) weren't run on Windows this session.
- **Linux `cargo test --workspace` must be re-run on potna or in CI.** The Unix paths were edited but not compiled here.

### 2026-10-23: RDPEI touch prototype in the spike; verified on this PC, phone test pending

Bud chose to prototype RDPEI before Step 2.
- **Patched `ironrdp-server`:** `host/gnomad-desktop-spike/vendor/ironrdp-server` is 0.13.0 plus a `DvcChannelFactory` hook (`RdpServer::add_dvc_factory`), wired in through `[patch.crates-io]`. `vendor/GNOMAD-PATCH.md` describes the patch; offer it upstream before shipping.
- **`src/rdpei.rs`:** the MS-RDPEI server side of `Microsoft::Windows::RDS::Input`.
  - Sends SC_READY at V200 (no pen and no multipen are advertised).
  - Decodes CS_READY, TOUCH (with the variable-length integer encodings and the optional rect/orientation/pressure fields) and DISMISS_HOVERING.
  - A malformed PDU is logged and dropped; it doesn't end the session.
- **`src/touch.rs`:** turns RDPEI frames into Windows `InjectTouchInput` on one dedicated thread.
  - Each injection lists every contact that's still down, as Windows requires.
  - A contact that goes up isn't freed until its frame is done, so pointer ids never repeat within one injection.
  - A finger held still is re-injected every 100 ms.
  - The channel closing cancels all contacts.
  - If an injection fails, everything is reset.
- `GNOMAD_SPIKE_TOUCH=off` or `run-spike.ps1 -Touch off` turns it off for A/B comparison.

Verified on this PC:
- 12 unit tests pass: decoding uses hand-assembled byte vectors from the spec, and the contact state machine covers multi-finger, simultaneous up+down, cancel, and the 10-contact limit.
- End to end over loopback, with an IronRDP test client given a minimal RDPEI client channel:
  - the channel negotiated through the patched hook
  - SC_READY → CS_READY (V200, 10 contacts)
  - three touch frames decoded
  - Windows accepted all three `InjectTouchInput` calls (down, move, cancelled up) with no error.

Not verified: that the phone's Direct Touch reports "native" against this server, and that a one-finger drag scrolls, a tap clicks, a long press right-clicks and a pinch zooms in real Windows apps. Also unverified: whether 100 ms refreshes are enough for a long hold. Those all need the iPhone test.

### 2026-10-23: Step 1 iPhone test, usable for click and type; touch scroll needs RDPEI

Bud ran the spike against the unmodified installed phone app. Full account: the 2026-10-23 Windows entry in `docs/host-compatibility-matrix.md`.

- **Worked:** the certificate prompt, NLA, a fast first frame, typing, rotation scale-to-fit, and background → foreground reconnect.
- **Didn't work:**
  - one-finger touch scrolling (it selects text)
  - clicks and keys on the lock screen, which is expected for a user process
- **Not measured:** CPU, fps while dragging, UAC.

**Gate: usable** for clicking and typing, so Steps 2 and 3 can go ahead.

Touch-scroll root cause: Direct Touch on the phone needs the MS-RDPEI touch channel, which GNOME Remote Desktop serves on Ubuntu. Without it the app drops to its absolute-mouse fallback, where a one-finger pan is a left-button drag. To fix it on Windows:
1. Get a hook for a custom dynamic channel into `ironrdp-server`, either a vendored patch or an upstream PR. 0.13 hard-codes its DVC list in `server.rs`.
2. Write an RDPEI server PDU codec. IronRDP has none.
3. Inject touch with the Win32 API (`InitializeTouchInjection`/`InjectTouchInput`, or a synthetic pointer device), which works on Home.

Until then, the phone's Mouse Compatibility mode should give wheel scrolling through the spike's `VerticalScroll` → `SendInput` path; that's untested. Whether RDPEI is in Windows v1 is Bud's call.

### 2026-10-23: Step 1 spike built; NLA and capture verified on loopback, iPhone test not yet run

Machine: Windows 11 Home, build 26200 (x64), Rust 1.94.1 `stable-x86_64-pc-windows-msvc`, VS Build Tools 2022. LAN IP `10.0.0.55` (Wi-Fi), Tailscale `100.117.28.55`. Primary monitor 1920×1080.

Built `host/gnomad-desktop-spike` (own `[workspace]`, not in `host/Cargo.toml`): `ironrdp-server` 0.13 + DXGI Desktop Duplication + `SendInput`. `run-spike.ps1` starts it with a throwaway generated login.

Answers from the crate source (ironrdp-server 0.13.0):
- **NLA is supported.** `with_hybrid(acceptor, pub_key)` advertises HYBRID + HYBRID_EX and runs CredSSP/NTLM against credentials set with `set_credentials`. TLS-only (`with_tls` + a `CredentialValidator`) also exists. The spike defaults to hybrid; `-Security tls` switches.
- Bitmap updates are diffed by the server against its own framebuffer, which a full-desktop bitmap initialises, so the spike sends one full frame per connection and then DXGI dirty and move rects.
- Default codecs: RemoteFX, QOI and QOIZ are advertised, and the client's capabilities pick one. `-Codecs "remotefx:off,qoi:off,qoiz:off"` forces plain bitmaps.

Verified on this PC over loopback, using IronRDP's own `screenshot` example as the client (not FreeRDP, and not the phone):
- An NLA (CredSSP) connection with the right password completes and produces a correct 1920×1080 frame with correct colours.
- A wrong password is rejected during CredSSP (`NSTATUS 0xc007030c`).
- The first full frame reached the encoder 216 ms after the session started.
- With the debug build and an active desktop, capture ran at 10–20 fps.

Not verified yet: anything from the iPhone/FreeRDP, input (`SendInput` mapping is written but untested), release-build CPU and fps, UAC and lock-screen behaviour, reconnect. Known spike gap: the cursor shape isn't sent (DXGI frames exclude it); the client is told to use its default pointer.

Next: Bud runs the iPhone test in "Test from the iPhone". Inbound TCP 3390 needs a temporary Private-profile firewall rule from an admin shell, removed afterwards.

### 2026-10-23: plan written, nothing run on Windows yet

- Investigated `host/modebid` and `host/modebi-cli` and found the Linux-only seams listed in Step 2. The rest of the daemon (axum HTTP API, pairing logic, file-path guards, portable-pty) is portable Rust.
- Bud's first review: Windows Home must be supported. The plan changed from "Home gets the companion only" to "GNOMAD ships its own IronRDP-based server".
- Open for Bud: the firewall rule and code signing (see "Key decisions").
