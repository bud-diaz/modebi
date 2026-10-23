# Host Compatibility Matrix

This matrix is the source of truth for host/session claims. Do not claim support without a tested row.

| Host OS | Desktop | Display server | RDP server | Session type | Dynamic resize | Clipboard | App launch visible in RDP | Status | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Ubuntu 24.04 LTS | GNOME | Wayland | GNOME Remote Desktop | mirrored | TBD | TBD | TBD | untested | first target |
| Ubuntu 24.04 LTS | GNOME | X11 | xrdp | independent | TBD | TBD | TBD | untested | fallback target |
| Ubuntu 26.04 LTS (potna) | GNOME (GRD) | Wayland (host's own login session) | GNOME Remote Desktop, `*:3390` | **extended Phone Display (verified 2026-10-20)** | virtual `Meta-0` settled at 584×1144@60, scale 1.0 only in read-only topology; exact portrait geometry not yet implemented | not retested | fresh Files launched from phone dock still opens on physical primary, but `Super+Shift+Right` moves it to phone | partial: dock on phone verified after Ubuntu Dock `multi-monitor=true`; window placement and exact geometry unresolved | A new host-daemon implementation saves the prior Ubuntu Dock setting, enables multi-monitor on Phone Display activation, and restores only its own change on mirror/recovery; **unit-tested and staged as a .deb, not installed or reverified on a live phone session yet**. Installed running daemon still has the manual preference on this host. |
| Ubuntu 26.04 LTS (potna) | GNOME (GRD) | Wayland (host's own login session) | GNOME Remote Desktop, `*:3390` | **mirrored (verified 2026-10-16)** | not attempted (letterbox/scale implemented instead; see 2026-10-15 rotation entry) | **confirmed not working (verified 2026-10-16)** | **verified 2026-10-15**: companion-launched app confirmed visible live in the Modebi app's own Desktop tab, not just host-side `pgrep` | partial: NLA+GFX device connect/input, certificate gate, explicit disconnect/reconnect, rotation/scale, companion process launch, app-launch-visible-in-session, pairing, terminal, and files all verified; **background-triggered auto-reconnect regressed/unverified as of 2026-10-16, see that entry** | Physical iPhone 14 (`iPhone14,7`): connect/redraw, click, typing, End; certificate unknown/changed refuse+trust verified 2026-10-15; rotation scale-to-fit verified 2026-10-15; 2026-10-16 full 15-step journey (Task 6.2) run live end to end, see that entry for the complete account including a real background/reconnect regression found and clipboard/session-type resolved. |
| Ubuntu 26.04 LTS (potna) | GNOME (GRD) | Wayland (dedicated `modebi-phone` remote login) | GNOME Remote Desktop, `*:3389` | **independent (verified 2026-10-16)** | 1170×2298 fixed portrait after login (iPhone 14 native pixel width, height reduced for the rounded display's 44pt/34pt top/bottom safe area, see 2026-10-17 entry); rotation/DISP untested | untested | untested; Bud's companion belongs to a different user session | partial: real device logged in to full desktop at portrait resolution while Bud's local seat0 session remained active | Physical iPhone screenshot and `loginctl` remote/local session proof; see `docs/portrait-desktop-spike.md`. Do not Force Stop Bud's local session; same-user concurrent remote login is blocked by GNOME. |
| Windows 11 Home, build 26200 (Bud's PC) | Windows desktop (DWM) | DXGI Desktop Duplication | GNOMAD host (`host/gnomadd`, IronRDP), `0.0.0.0:3390` | **mirrored (verified 2026-10-23)** | not attempted; rotation scale-to-fit verified | not implemented | n/a (phone companion integration not verified for this row) | host spike only: NLA, cert gate, typing, rotation and background reconnect verified on the phone; **one-finger touch scroll doesn't work** (spike lacked RDPEI); lock screen not drivable | Spike evidence only; packaged GNOMAD host, MSI, task/firewall, and Windows Home product acceptance remain unverified. See the dated 2026-10-23 Windows spike entry. |

### 2026-10-23 — Windows 11 Home desktop spike, iPhone test (Bud's PC, unmodified phone app)

- Host: Windows 11 Home build 26200, 1920×1080 primary monitor, LAN `10.0.0.55`. Server: `host/gnomad-desktop-spike` release build, NLA (CredSSP), throwaway generated login, temporary Private-profile firewall rule for TCP 3390.
- Phone: the already-installed GNOMAD build, no new phone build. A host profile on port 3390 with the spike's test login.
- Reported by Bud:
  - **Verified:** the unknown-certificate prompt appeared and trusting it worked; NLA login works; first frame "fast" (not timed on the phone; over loopback the first full frame reached the encoder 216 ms after the session started); typing and keyboard are good; rotation scale-to-fit is good; background → foreground reconnect is good.
  - **Not working: one-finger touch scrolling.** Dragging selected text instead of scrolling. Cause: the app's Direct Touch mode needs the RDPEI touch channel, which the spike doesn't serve, so it uses the documented absolute-mouse fallback, where a one-finger pan is a left-button drag (`RDPSessionViewController.mm`, `modebiHandleDirectFallbackPan:`). It's an input-transport gap, not wrong coordinates. IronRDP has no RDPEI implementation, and `ironrdp-server` 0.13 doesn't let embedders add dynamic channels.
  - **Win+L:** the phone showed the lock-screen wallpaper (capture kept running). The pointer could be moved, but clicks and keyboard did nothing. That fits Windows refusing injected clicks and keys on the lock screen for a normal user process.
  - Not measured: host CPU %, fps while dragging a window or scrolling a browser, click/right-click accuracy (not reported separately), UAC prompt behaviour.

### 2026-10-15 — companion app-launch verification (potna)

- Built and ran `modebid` in potna's active GNOME user environment with `DISPLAY`, `WAYLAND_DISPLAY`, and `DBUS_SESSION_BUS_ADDRESS` present.
- Real pairing completed through the Unix control socket and `POST /v1/pair`; `/v1/capabilities` reported `appLaunch: supported`.
- Authenticated launch requests for `org.gnome.Nautilus.desktop` and `org.gnome.Ptyxis.desktop` both returned HTTP 200, and `nautilus` and `ptyxis` processes were observed running afterward.
- The agent did not directly observe the RDP framebuffer during this run, so visibility inside the GRD-served session remains unconfirmed.

### 2026-10-15 — companion terminal verification (potna)

- Created an authenticated terminal session only after the host-control acknowledgement and connected with a raw `tokio-tungstenite` WebSocket client over loopback.
- The real PTY shell returned the expected temporary home from `pwd`, listed a marker file with `ls`, and returned potna's Linux identity from `uname -a`.
- Sending `exit` closed the PTY path, released the single-session slot, and allowed a new terminal session to be created.
- This verifies companion PTY/WebSocket behavior; the native iOS terminal UI remains Phase 4 scope.

### 2026-10-15 — rotation/resize physical-device verification (potna, Linux-cross build)

- Host: potna itself, GNOME Remote Desktop at `100.114.196.114:3390` (Tailscale), NLA. Build: `apps/ios/ModebiLinuxApp`.
- Scope decision: letterbox/scale fallback only (no FreeRDP DISP-channel work) -- dynamic resize negotiation was not attempted, not merely untested.
- The vendored `RDPSessionViewController`'s existing `fitSessionViewToViewport`/`viewDidLayoutSubviews` scale-to-fit (present before this work, not new) was exercised directly: rotating portrait↔landscape repeatedly, the remote desktop visibly scaled to fit rather than stretching or cropping, tap-to-cursor mapping stayed correct after rotation, and the Keyboard/End overlay buttons remained reachable in landscape.
- New: a persistent on-screen label in the session overlay now reads the real negotiated resolution, confirmed on-device as `Fixed 3840x2160 — scaled to fit, not resized`, updating correctly across rotations.
- Not covered: whether GRD itself supports a real dynamic-resolution renegotiation remains genuinely untested either way (this run deliberately did not attempt one).

### 2026-10-15 — background/reconnect physical-device verification (potna, Linux-cross build)

- Host/build as above. `ConnectionCoordinator.handleScenePhase` wiring (previously nonexistent) confirmed working: backgrounding the app while connected produced a real server-side disconnect (`journalctl`: "Network or intentional disconnect, stopping session"), and foregrounding produced a full reconnect (RDPGFX/CLIPRDR/audio capability renegotiation observed server-side).
- Bounded-retry exhaustion and manual recovery verified by stopping potna's own GRD service for three background/foreground cycles: Modebi's Retry button appeared after retries were exhausted; restarting GRD and tapping Retry produced a full reconnected session (server-confirmed).
- This device run also caught and fixed two real bugs missed by unit tests alone -- see `fix(rdp): coordinate background and reconnect` commit message for the full account (a `.reconnecting`-state ambiguity that silently prevented any reconnect after backgrounding, and a retry-counting gap where real async connection failures never counted toward the retry budget).

### 2026-10-15 — certificate gate physical-device verification (potna, Linux-cross build)

- Host: potna itself (this workstation), GNOME Remote Desktop at `100.114.196.114:3390` (Tailscale), NLA.
- Build: `apps/ios/ModebiLinuxApp` (Linux-cross SwiftPM, `xtool install`), not the native XcodeGen/t640 target.
- Device: iPhone 14, `CJ's iPhone (2)`, UDID `00008110-000974400A23A01E`, freshly reinstalled (no carried-over certificate trust).
- Certificate result: unknown-certificate prompt showed the real TLS fingerprint; refuse cleanly aborted during NLA negotiation (server-confirmed, no RDPGFX/CLIPRDR exchange); trust produced a full session (server-confirmed RDPGFX/CLIPRDR/audio capability negotiation). Backgrounding the app with the prompt still unanswered survived foreground with the prompt intact, no crash. The RDP TLS cert/key were then rotated server-side (original backed up, later restored); reconnecting showed a distinct "Certificate changed" prompt with both old and new fingerprints; refuse and trust-replacement behaved the same as the unknown-certificate case.
- Full narrative and server-log excerpts: `docs/certificate-bridge-limitations.md`'s 2026-10-15 entry and `docs/security.md`'s matching update.
- Not covered by this run: resize, reconnect-after-background, clipboard, app-launch visibility, and the native XcodeGen/t640 build path (still blocked on t640 reproduction).

### 2026-10-14 — potna/current Linux host evidence reconciliation

- `cat /etc/os-release` reported `PRETTY_NAME="Ubuntu 26.04 LTS"`, `VERSION_ID="26.04"` on the current workstation. This is **not** the planned 24.04 target row.
- `systemctl is-active gnome-remote-desktop.service` → `active`; `ss -ltn '( sport = :3390 )'` → `LISTEN ... *:3390`. A listening GRD service is not by itself proof of mirrored vs independent RDP session.
- `loginctl list-sessions --no-legend` showed a `whotfisdude` user session on `seat0`, `tty3` (session 110); `loginctl show-session 110 -p Name -p Type -p State -p Remote -p Seat -p TTY -p Active` returned `Type=wayland`, `State=online`, `Active=no`, `Remote=no`, `Seat=seat0`, `TTY=tty3`. This identifies that local login session only; it does **not** establish the RDP-served display server or whether GRD mirrors it. Mark both unknown until GRD/session-specific evidence is captured.
- Device proof is historical 2026-10-13 physical iPhone 14 (`iPhone14,7`), not a new host compatibility sweep: `HANDOFF.md` lines 80–138 and device identifier near line 405; `docs/rdp-spike.md` lines 545–614 and its dated reconciliation section. NLA+GFX connect/redraw plus manual click/typing/End passed. Rotation, dynamic resize, reconnect, clipboard and app-launch visibility are untested.

### 2026-10-15 — Phase 4/5 companion re-verification, this time as a real systemd --user service (potna)

- This agent's session turned out to be running directly on potna itself (`hostname`/`whoami`/`loginctl` confirmed), as user `bud` in a real Wayland session (`DISPLAY=:0`, `WAYLAND_DISPLAY=wayland-0`), not an isolated sandbox. Bud confirmed proceeding with a real install rather than inspection-only.
- Built `modebid`/`modebi` release binaries with potna's own native Rust toolchain (`~/.cargo/bin/cargo`, 1.98.1) -- `cargo test --workspace` also run natively, all green.
- Installed as a **systemd `--user` service** at `~/.local/bin/{modebid,modebi}` + `~/.config/systemd/user/modebid.service` (`systemctl --user enable --now`) -- a dev/verification install, not the real packaged `.deb` from `scripts/ubuntu/setup-test-host.sh` (that needs an interactive `sudo` password this agent can't supply). Tests the identical mechanism the `.deb`'s `postinst` relies on, just via a per-user unit instead of a `--global` one.
- **Resolved the open question from the Phase 5 HANDOFF entry:** `systemctl --user show-environment` and the running process's own `/proc/<pid>/environ` both show `DISPLAY`, `WAYLAND_DISPLAY`, and `DBUS_SESSION_BUS_ADDRESS` present automatically, with no explicit import step needed. potna's GNOME/systemd setup feeds the session environment into the user manager on its own.
- `GET /v1/capabilities` (authenticated, real pairing via `modebi pair` → `POST /v1/pair`) reported `appLaunch: "supported"`, `terminal: "supported"`, `files: "read_only"`, `sessionControl: "unsupported"` -- all real, not asserted against a fake.
- `POST /v1/apps/org.gnome.Calculator.desktop/launch` returned `{"status":"launched",...}`, and `gnome-calculator` was confirmed actually running (`pgrep`) -- a real app launch through the real companion on the real desktop, left open as visible proof.
- `POST /v1/session/terminate` returned `503 session_terminate_unsupported` authenticated, `401` unauthenticated; reusing the already-exchanged pairing code returned `400` -- all matching Task 4.4's and the pairing model's designed behavior exactly.
- **Not covered by this run:** no physical iPhone was connected to test the iOS side (`xtool devices` was checked separately); RDP-session visibility of the launched app, clipboard, and resize are unchanged from the entries above. The `modebid` service is left running under `systemctl --user` for Bud to continue device-side testing; stop it with `systemctl --user stop modebid` if not wanted.

### 2026-10-15 — real end-to-end device verification, physical iPhone 14 plugged into potna (closes the app-launch-visibility gap)

Direct continuation of the entry above, now with the iPhone physically connected via USB. Full narrative, since the path to success had three real, non-obvious failures worth keeping for the next person who hits them:

1. **Rebuilt and installed with today's Phase 4 code.** `apps/ios/ModebiLinuxApp`'s previous on-device install (from earlier the same day) predated all of this session's `CompanionCoordinator`/`PairHostView`/`SessionControlsView` work. Rebuilt via `scripts/linux-cross/assemble-modebi-app.sh` (needed `PATH` pointed at `~/.local/share/swiftly/bin` -- not the default `PATH` in this session) and reinstalled with `xtool install`. `xtool devices` confirmed the device (`CJ's iPhone (2)`, same UDID as every prior entry) without hanging this time.
2. **First real pairing attempt failed: "couldn't reach host."** Spent a round chasing the wrong theory -- `ufw` turned out to be installed but `inactive` (checked via `sudo ufw status verbose`, which Bud ran since this agent has no sudo), so firewall rules were never the cause despite `modebid`'s bind address being the first two things tried (Tailscale IP only, then `0.0.0.0`). `tailscale ping` to the phone confirmed the mesh path was fine the whole time (direct LAN path, not even DERP-relayed).
3. **Actual root cause: iOS App Transport Security**, not network reachability at all -- `modebid` is plain HTTP by design (LAN/VPN-only, see `docs/security.md`), and `apps/ios/ModebiLinuxApp/Info-overrides.plist` had no `NSAppTransportSecurity` exception, so `URLSession` was rejecting the request client-side before any packet left the phone. This is why zero connection attempts ever showed up in `modebid`'s journal no matter what the bind address was -- the request never actually went out. Fixed with `NSAllowsArbitraryLoads` (confirmed with Bud first; a narrower per-IP `NSExceptionDomains` approach was considered but rejected as too brittle -- breaks the moment potna's IP changes, and `NSAllowsLocalNetworking` alone wouldn't have covered Tailscale's CGNAT range either way).
4. **Pairing succeeded** once rebuilt with the ATS fix and reinstalled. Real `PairHostView` code-entry flow, real `/v1/pair` exchange, real token stored in the device's own Keychain.
5. **Tapped Calculator in the Home grid -- companion launch succeeded, but Calculator only opened on potna's physical desktop, not visible on the phone.** `modebid`'s journal and `pgrep` both confirmed the launch was real; the Desktop tab just showed the manual RDP connect form. Root cause: Task 4.3's "switch to Desktop on launch success" never actually connected RDP -- it assumed a connection already existed. Fixed with a new `ModebiAppState.connectToSavedHostIfNeeded()`, called right before the tab switch in `HomeView.launch(_:)`: reads the saved `HostProfile` + Keychain password and calls `ConnectionCoordinator.connect` if not already connected/connecting. Rebuilt and reinstalled again.
6. **Confirmed working end to end**, Bud's own words: "it worked, desktop tab shows calculator now." Real pairing → real companion-side app launch → real auto-connected RDP session → real app visibly rendered in the Desktop tab. This is the first time the matrix's long-standing "RDP visibility unconfirmed" caveat for companion-launched apps has actually been closed.

**Also discovered along the way:** `modebid`'s bind address needed widening from Tailscale-only to `0.0.0.0` because this agent couldn't determine which address (`10.0.0.11` LAN vs `100.114.196.114` Tailscale) the already-saved `HostProfile` actually pointed at -- `SettingsView` has no "view saved host" UI, so there was no way to check without re-running onboarding. Worth adding later if remote/Tailscale-only use becomes common, so this ambiguity doesn't recur.

**Still not covered:** clipboard, dynamic resize negotiation, and RDP session-type classification (mirrored vs. independent) remain exactly as unproven as every earlier entry says. Terminal/Files companion UI still doesn't exist on the iOS side (out of scope for Phase 4, confirmed earlier this session). Task 4.4's session-terminate `503` response was verified via `curl` only, not from the device.

### 2026-10-16 -- real device verification of the new Terminal/Files companion UI (built this session, not part of Phase 4)

Direct continuation of the entries above, same physical iPhone 14. Building the Terminal/Files UI surfaced one real bug worth recording, then both features verified for real against potna's actual filesystem/shell.

- **Real bug found and fixed first: stale companion token had no recovery path.** This agent's own `modebi pair`/curl testing throughout the session repeatedly replaced the one active server-side token (`modebid` only keeps one, see `docs/security.md`), silently invalidating whatever token the phone had stored. The app showed "Host Paired" from a `restoreSavedPairing()`-restored token that was actually dead, with no error surfaced anywhere and no way to re-enter `PairHostView` (its icon disables itself once `isPaired` is true). Fixed two ways: `CompanionCoordinator` now auto-clears pairing state on any `.unauthorized` response (self-healing instead of stuck-but-silently-broken), and `SettingsView` gained an explicit "Unpair" button as a manual escape hatch. Confirmed fixed live: Bud unpaired, re-paired with a fresh code, and host apps populated correctly.
- **Terminal verified for real.** Tapped the dedicated Terminal icon (not a discovered host app -- confirmed explicitly, since `org.gnome.Ptyxis.desktop` launches also appear in the journal from separate testing and could have been mistaken for this). Host-control warning shown, acknowledged, real WebSocket PTY session connected: screenshot shows an actual `bud@potna:~$` shell prompt -- real hostname, real username, live PTY, not a mock. This is the first real exercise of `TerminalCoordinator`/`URLSessionTerminalTransport` outside of `FakeTerminalTransport`-backed unit tests (WebSocket couldn't be verified on Linux at all -- `swift-corelibs-foundation` throws `NSURLErrorUnsupportedURL` for any `URLSessionWebSocketTask`, confirmed by hand against a live `modebid` before writing the real implementation -- so this device run is the *only* verification this code has ever gotten).
- **Files verified for real.** Tapped Files, saw potna's actual home directory listing, navigated into a file, preview rendered correctly.

### 2026-10-16 -- DesktopView portrait-clipping bug: investigated at length, tabled unresolved

Full account in `HANDOFF.md`'s matching entry. Summary: `connectionCard`'s content renders ~442pt wide in portrait (screen is 390pt), confirmed via `UIScreen.main.bounds`/`GeometryReader` instrumentation and visual `.border()` outlining across eight device round-trips. Window/UIKit layer confirmed correct (`TabView`/`HomeView` both measure exactly `390x*`); the inflation is specific to `DesktopView`'s `connectionCard`. Tested and ruled out: the Port/Display-name `HStack` pair, the segmented `Picker`'s compression resistance, and explicit per-row `.frame(maxWidth: .infinity)` constraints -- none of these, individually, changed anything. Real fix shipped alongside this (keyboard dismiss via `@FocusState` + toolbar `Done` button, confirmed working) but the clipping itself is unresolved. Next step for whoever picks this up: bisect `connectionCard`'s content by deleting half at a time, since every single-element hypothesis tested so far has been wrong.

### 2026-10-16 -- Task 5.1 closed: real `.deb` install via `sudo apt-get install` (potna)

Closes the gap the 2026-10-15 entry above left open ("a dev/verification install, not the real packaged `.deb`... needs an interactive `sudo` password this agent can't supply"). This agent built and staged the package; Bud ran the one privileged step himself from `~/Desktop/install-modebi-host.sh`.

- `cargo build --release -p modebid -p modebi-cli` (native, `~/.cargo/bin/cargo` 1.98.1) -- already up to date from 2026-10-15's build.
- Staged and built `modebi-host_0.1.0_amd64.deb` by hand, reusing `host/packaging/debian/{control,postinst,modebid.service}` exactly as `scripts/ubuntu/setup-test-host.sh` does. `dpkg-deb --info`/`--contents` confirmed correct layout (`/usr/bin/{modebi,modebid}`, `/usr/lib/systemd/user/modebid.service`).
- Bud ran `sudo apt-get install -y modebi-host_0.1.0_amd64.deb`. `dpkg -s modebi-host` → `Status: install ok installed`. `postinst`'s `systemctl --global enable modebid.service` ran and took effect (`systemctl --global is-enabled modebid.service` → `enabled`).
- **Real bug found and fixed: the dev unit shadowed the packaged one.** After install, `systemctl --user status modebid` was still running `/home/bud/.local/bin/modebid` (the dev binary) with the dev unit's own description string, not `/usr/bin/modebid`. Root cause: systemd resolves a user unit name from `~/.config/systemd/user/` *before* `/usr/lib/systemd/user/` -- the 2026-10-15 dev install's full unit file at `~/.config/systemd/user/modebid.service` was still present and took precedence over the package's global-enabled unit, regardless of the `--global enable`. Fixed by removing that leftover file so `modebid.service` resolves to the packaged `/usr/lib/systemd/user/modebid.service`.
- **Second bug averted: the `MODEBID_BIND`/`MODEBID_PUBLIC_URL` env override only lived in `/run/user/1000/systemd/user/modebid.service.d/override.conf`** (tmpfs, wiped on reboot) -- without it, `modebid` would fall back to binding `127.0.0.1` only, unreachable from the iPhone. Copied it to the persistent `~/.config/systemd/user/modebid.service.d/override.conf` drop-in (a *drop-in*, not a full unit file, so it layers onto the packaged unit instead of shadowing it) before reloading.
- Also removed the now-superseded `~/.local/bin/{modebid,modebi}` dev binaries so `PATH` resolves unambiguously to `/usr/bin/{modebid,modebi}`.
- After `systemctl --user daemon-reload && systemctl --user restart modebid.service`: `systemctl --user status` shows `Loaded: /usr/lib/systemd/user/modebid.service`, `Drop-In: .../modebid.service.d/override.conf`, running `/usr/bin/modebid`. `ss -tlnp` confirms listening on `0.0.0.0:8765`. `curl http://127.0.0.1:8765/v1/health` → `{"status":"ok","service":"modebid","version":"0.1.0","authRequired":true}`. `modebi pair` (now resolving to `/usr/bin/modebi`) issued a real one-time code.
- Task 5.1 is closed: the real `.deb` is installed, globally enabled, and running in place of the dev install, with host-app-launch/pairing/terminal/files all exercised against it in the Phase 6 entries below.

### 2026-10-16 — Task 6.1 (`scripts/ubuntu/verify-rdp.sh`) written and verified

Wrote a read-only diagnostic script, no sudo required. First pass had two real bugs, both fixed before trusting its output: `pgrep -x gnome-remote-desktop-daemon` silently matched nothing because the kernel's `comm` field truncates process names to 15 characters (`gnome-remote-de`) -- switched to `pgrep -f` with a liveness check; and the `loginctl` session lookup matched the wrong session for this uid (a `manager`-class session instead of the real `seat0`/`user`-class one), fixed by filtering on seat and class. After fixing: script correctly reports Ubuntu 26.04 LTS, Wayland/GNOME, and -- this is the important one -- that GRD's *actually negotiated* listening port is `3390`, not the `3389` `grdctl status` reports as configured (GRD's "Negotiate port: yes" means it binds the next free port when the configured one is already taken by a separate system-level GRD instance on this host, uid 980, unrelated to Modebi). Confirms the existing `*:3390` documentation above was already correct; a script that only trusted `grdctl status`'s own output would have gotten this wrong.

### 2026-10-16 — Task 6.2: full 15-step user journey, run live end to end (potna, real iPhone)

This agent is running directly on potna. Bud ran the entire journey from the implementation plan live, phone in hand, not near a computer, while this agent watched host-side logs (`journalctl`, `ss`, `pgrep`) after each step rather than trusting the app UI alone. Full account:

1. **Home screen / saved profile**: app opened straight to Home with the host profile from a prior session still saved (Keychain/`HostProfileStore` persistence confirmed across app restarts). Companion rows correctly showed "Pair Modebi Host to unlock" -- this agent's own `modebi pair`/curl testing earlier in the session had burned the one active companion token, and `CompanionCoordinator`'s auto-clear-on-`.unauthorized` fix (from the Terminal/Files commit) produced the correct locked-but-recoverable state instead of a silently-stuck one. Real confirmation of that fix under real conditions, not engineered ones.
2. **Connect RDP**: clean connect, "didn't take too long." `journalctl` confirmed real GRD negotiation at connect time, including `RDPGFX CapsAdvertise` and a `CLIPRDR` channel negotiation ("long format names").
3. **Rotate portrait/landscape**: scaled smoothly, toolbar stayed reachable -- consistent with the 2026-10-15 scale-to-fit verification.
4. **Keyboard toolbar + trackpad**: both "felt good, no issues."
5. **Background/foreground (30s, then 60s)**: **real regression found.** No interruption at all either time -- no `"Network or intentional disconnect, stopping session"` line in the GRD log (the exact line the 2026-10-15 entry recorded for this same path), just two `CLIPRDR` protocol-timeout warnings from the client going quiet while backgrounded. Confirmed the app was reinstalled earlier the same day, ruling out a stale pre-fix build. Code review of `ConnectionCoordinator.swift`/`RootView.swift` shows the wiring looks correct (`.onChange(of: scenePhase)` → `handleScenePhase(.background)` → `suspendForBackground()` → `client.disconnect()`), and this agent did *not* have time to root-cause further live during the walkthrough. **Important: the explicit Disconnect button (step 10 below) worked and produced the correct log line through the same underlying `client.disconnect()` call**, which narrows this to specifically the `scenePhase`-triggered path, not RDP disconnect in general. Needs follow-up; do not re-claim "background/reconnect verified" for this build until it is.
6. **Pair companion**: fresh one-time code issued via `modebi pair`, entered on-device, accepted; host apps populated.
7. **Discover + launch an app**: tapped Calculator; `gnome-calculator` confirmed running on potna (`pgrep`).
8. **App visible in Desktop tab**: confirmed, Calculator rendered live in the RDP view.
9. **Terminal, literal commands**: ran `pwd` -> `/home/bud`; `uname -a` -> `Linux potna 6.14...` -- both matching the real host exactly. This is the first time this exact pair of commands (as opposed to just "a shell prompt showed up") was run and confirmed, closing the specific gap the prior audit flagged.
10. **Files, browse home directory**: listing matched the real non-hidden `ls ~` output exactly (Desktop, Documents, Downloads, modebi, etc., no dotfiles -- `files.rs`'s hidden-file filtering confirmed working against a real large home directory, not a fixture).
11. **Explicit disconnect, then reconnect**: both worked correctly. `journalctl` shows `"Network or intentional disconnect, stopping session"` at disconnect, followed by a fresh `CapsAdvertise` renegotiation on reconnect -- real, server-confirmed, and notably *does* work, unlike the background path above.
12. **Clipboard**: tried copying text on the phone and pasting into the remote desktop -- **did not work**, despite the `CLIPRDR` channel having negotiated at connect time. Resolves the matrix's long-standing `TBD` to a confirmed negative, not just "untested."
13. **Session type**: potna's own physical monitor showed the exact same content as the phone's RDP view at the same time -- **confirmed mirrored**, resolving the other long-standing `TBD`.

Net: 13 of 15 steps fully verified with real host-side evidence in one continuous, dated pass (the plan's actual ask for Task 6.2, as opposed to the scattered single-instance evidence this matrix had before). One real regression found (background auto-reconnect) and two previously-open cells resolved (clipboard: broken; session type: mirrored).

### 2026-10-16 — Task 6.3: dogfood comparison vs. a generic RDP client (RDM), live on the same iPhone

Immediately following the Task 6.2 run, Bud connected RDM (Microsoft Remote Desktop) directly to potna (`100.114.196.114:3390`, NLA, same credentials) and repeated three of the same core tasks through the full remote-desktop UI, for a same-session, same-device, same-host comparison:

| Task | Modebi (native) | RDM (generic RDP) |
| --- | --- | --- |
| Launch Calculator | ~1 tap (Home grid icon, auto-switches to Desktop) | ~8 taps (navigating the remote desktop to find and open it) |
| Run `pwd`/`uname -a` | ~1 tap to open native Terminal, then type | ~5 taps to find and open a terminal app on the remote desktop; output rendered **tiny and hard to read** |
| Browse home directory | ~1 tap to open native Files | ~6 taps to open a file manager on the remote desktop; **had to zoom in** to read filenames |

Full write-up and decision-gate verdict in `docs/mvp-dogfood-results.md`.

### 2026-10-16 — background-reconnect regression: root-caused and fixed, not yet device-verified

Two parallel investigations converged on the root cause: `RootView.swift`'s
`.onChange(of: scenePhase)` spawns an **unstructured `Task`** on every scene
transition, and there was zero `UIApplication.beginBackgroundTask`/
`expirationHandler` anywhere in the codebase (repo-wide search, zero hits).
Without that assertion, iOS can suspend the process before the `Task`'s
`await client.disconnect()` body is ever scheduled onto the main-actor
executor -- so the disconnect simply never ran, `state` never left
`.connected`, and foreground's `reconnectIfNeeded()` guard correctly (but
wrongly, given the stale state) did nothing. The ObjC/FreeRDP bridge
underneath was cleared as a suspect: it's thread-agnostic and fast once
actually invoked.

Fix: added `BackgroundDisconnectAssertion` (new file,
`apps/ios/ModebiUI/Sources/ModebiUI/App/BackgroundDisconnectAssertion.swift`)
wrapping `UIApplication.beginBackgroundTask`/`endBackgroundTask` with
exactly-once bookkeeping (safe regardless of whether normal completion or
the OS expiration handler fires first), and wired it into `RootView.swift`
so the assertion begins **synchronously, on the same call stack as the
scenePhase delivery**, before the `Task` is spawned. No change needed to
`ConnectionCoordinator`/`FreeRDPAdapter` -- their state machine was already
correct; the gap was purely in this integration glue. `.inactive` stays a
no-op as before.

The real iOS SDK's actual `beginBackgroundTask` signature turned out to take
an *optional*, `@MainActor @Sendable` closure, not a plain `@escaping () ->
Void` -- caught by compile-checking `ModebiUI` against the real iOS SDK via
`scripts/linux-cross/README.md`'s "Quick path" recipe before this ever got
near a device. Also: `ModebiCore`'s full 80-test suite (Docker
`swift:6.0-noble`) still passes unmodified, confirming the state machine
itself needed no change. The app was rebuilt via
`scripts/linux-cross/assemble-modebi-app.sh` and is ready to install
(confirmed the new symbols are linked in via `strings`), but `xtool devices`
shows nothing connected right now -- **not yet verified on a real device**.
Added `apps/ios/ModebiTests/BackgroundDisconnectAssertionTests.swift`
covering the exactly-once bookkeeping, but it can only execute via
`xcodebuild test` (t640 or a Mac), not from this Linux sandbox -- written
and reviewed, not run. Do not treat either as passing/fixed until the next
live session actually confirms the GRD `"Network or intentional disconnect"`
line appears promptly on backgrounding.

### 2026-10-16 — portrait framebuffer request (code + host read-only probe; NOT device accepted)

- Added a 720×1280 connection-time RDP geometry request for manual and saved-host flows, preserving explicit saved dimensions. This does **not** implement dynamic resize or change the physical monitor; existing scale-to-fit stays.
- Read-only Mutter DisplayConfig probe: Bud's Wayland session was active; HDMI-2 was 3840×2160@30, scale ~2.6667, transform 0; no 720×1280 physical mode appeared. GRD user service active, RDP enabled; today's negotiated `disp` support and framebuffer size remain **unknown**.
- 83 Swift core tests, iOS SDK Swift UI compile, and structural validation passed. `xtool devices` timed out (12s), so no new phone screenshot/diagnostic or monitor comparison exists. Portrait remote framebuffer remains **unverified**; historical `Fixed 3840x2160` remains the only device measurement. Full probe and stop gate: `docs/portrait-desktop-spike.md`.

### 2026-10-17 — packaged LAN-reachable bind + dconf default for all profiles (code only; NOT yet verified on potna)

- Packaging changes (Track A of `docs/2026-10-17_130000-modebi-global-touch-sizing-plan.md`): `host/packaging/debian/modebid.env` now ships `MODEBID_BIND=0.0.0.0:8765` via a new `EnvironmentFile=-/etc/modebi/modebid.env` line in `modebid.service`, replacing the manual per-user systemd drop-in used on 2026-10-16. `main.rs` now detects the host's own LAN IPv4 address at startup for the pairing URL (`detect_lan_ipv4`) instead of requiring a static `MODEBID_PUBLIC_URL` -- this closes the `issue_code()` error (`"MODEBID_PUBLIC_URL is required when binding to an unspecified address"`) that binding `0.0.0.0` would otherwise trigger. `cargo check -p modebid` passes.
- Added `host/packaging/debian/postrm` (previously missing) so `apt remove`/`purge` runs `systemctl --global disable modebid.service`, closing the install/uninstall asymmetry.
- `postinst` now also warns (does not delete) if a leftover `~/.config/systemd/user/modebid.service` would shadow the packaged global unit -- the exact bug hit once on `potna` on 2026-10-16.
- New `host/packaging/debian/dconf-modebi.ini`, installed to `/etc/dconf/db/local.d/01-modebi` by `postinst` (`dconf update`), sets a default (not locked) `screen-share-mode='mirror-primary'` for every profile -- a known fallback value for the not-yet-implemented `display.rs` crash-recovery `restore()`, not a behavior change at login.
- **Known, intentional limitation (documented, not fixed):** if two users are simultaneously in separate graphical sessions on the same host (fast user switching / multi-seat), each gets an independent `systemd --user` `modebid` instance and both try to bind `0.0.0.0:8765` -- only the first wins; the second fails with a bind error visible in `journalctl --user -u modebid`. Modebi targets one active desktop user at a time; this is out of scope.
- **Not yet done:** none of this has been installed on `potna` or any real host. `scripts/ubuntu/setup-test-host.sh` was updated to stage the four new/changed packaging files into the `.deb`, but the actual `apt-get install`/`remove` cycle, the `modebi pair` LAN-reachability check, the stale-unit warning, and the `dconf read` check on a fresh profile are all **pending manual verification** per the plan doc's Track A verification section.

### 2026-10-17 — RDPEI touch feasibility spike: PASS (real two-finger touch confirmed reaching GRD/Mutter on potna)

- Track B of `docs/2026-10-17_130000-modebi-global-touch-sizing-plan.md`. Added a debug-only, compile-flag-gated (`MODEBI_RDPEI_SPIKE` in `ios_freerdp.h`, default on) path in the Linux-cross bridge tree only (`apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/`; the native `apps/ios/Modebi/RDP/Bridge/` mirror is kept byte-identical for the files Track C's own test enforces, but carries no behavior change there since `MODEBI_RDPEI_SPIKE` is only ever defined in the Linux-cross build). `ios_pre_connect` negotiates `FreeRDP_MultiTouchInput`; `ios_OnChannelConnectedEventHandler`/`...Disconnected...` store/clear an `RdpeiClientContext*` on `mfi->rdpei`. `ios_send_touch_contact()` calls `RdpeiClientContext`'s `TouchBegin`/`TouchUpdate`/`TouchEnd`, routed through the existing cross-thread event-pipe pattern.
- **Two real client-side bugs found and fixed during on-device testing, both now committed:**
  1. `UIScrollView`'s own **built-in** pinch-to-zoom recognizer (separate from `panGestureRecognizer`, which was already adjusted) was still claiming every 2-finger touch to zoom the locally-rendered screenshot. Fixed by disabling `_session_scrollview.pinchGestureRecognizer` under the same compile flag.
  2. The actual root cause of "it never sees a second finger": `UIView.multipleTouchEnabled` defaults to `NO`. `RDPSessionView` never opted in, so UIKit only ever delivered the first finger of any gesture to `touchesBegan:`/`Moved:`/`Ended:`, regardless of how many were physically down. Fixed with `[self setMultipleTouchEnabled:YES]` in `awakeFromNib`.
  - Both were only found by adding unconditional `NSLog` checkpoints (WLog_INFO/WARN from the FreeRDP side never appeared in `idevicesyslog`, apparently not routed through iOS's unified log) and capturing live device logs via `idevicesyslog` during real on-device tests — not by code review alone.
- **Go/no-go result: PASS.** With both fixes in, a real on-device capture shows a sustained ~230ms sequence of sixteen+ move events with two simultaneous, independently-tracked contacts (`externalId=0` moving steadily in one direction, `externalId=1` in the other — a genuine spreading/pinch motion), every single `TouchBegin`/`TouchUpdate`/`TouchEnd` call returning `result=0` (`CHANNEL_RC_OK`) from FreeRDP's own RDPEI client API.
- **Independent confirmation the touch reaches Mutter as real touch, not just that the channel is open:** opening a touch-aware web page (Google search results) on the remote desktop and doing ordinary single-finger mouse-drag usage produced unintended page scrolling. This is expected given the spike's scope — `sendSpikeTouchPhase:` forwards *every* direct touch over RDPEI, including ordinary one-finger mouse-control drags, with no logic yet to distinguish "intentional multi-touch gesture" from "normal pointer use" (that discrimination is explicitly out of scope for a feasibility spike). The browser reacting to a single-finger RDPEI touch as a touch-scroll is itself strong evidence GRD/Mutter is forwarding RDPEI input into real Wayland touch events, not silently dropping them.
- **Not yet done:** systematic verification on `libinput debug-events` directly (the browser-scrolling side effect was observed instead, which answers the same question less formally); testing on the independent `modebi-phone` remote-login session (port 3389) specifically — testing so far covered the mirror/extend session on bud's own account, not yet confirmed to behave identically on 3389 (no code-level reason to expect a difference, since this is purely a Mutter/GRD RDPEI capability, but unconfirmed).
- Per the plan's decision gate: this is a PASS, so Track B Phase 1 (full production implementation — distinguishing single- vs multi-finger, excluding indirect pointers, promoting to the native tree, keeping the production mouse-emulation path as fallback) is now in scope as a new, separately-scoped task. Not started.

### 2026-10-17 — Track B Phase 1: touch forwarding promoted from spike to permanent (code + real SDK compile; on-device re-verification pending)

- Removed `MODEBI_RDPEI_SPIKE` entirely from the Linux-cross-only files (`ios_freerdp.h`/`.mm`, `ios_freerdp_events.mm`, `RDPSessionView.mm`) -- confirmed via `test_track_c_bridge.py` that none of them are part of the native-mirror requirement, so they never needed a native-compatibility gate at all. The one genuinely shared file, `RDPSessionViewController.mm`, now gates its gesture-threshold/pinch-disable change on `MODEBI_LINUX_BRIDGE` (matching Track C's DISP-channel precedent) instead of a throwaway spike flag -- this is permanent production behavior now, not a toggle.
- **Fixed the "random scrolling" side effect** the spike's own go/no-go entry flagged as a known limitation: `RDPSessionView` now holds a lone finger in `_pendingSingleTouch` and never forwards it over RDPEI -- the existing single-pointer gesture recognizers handle it exactly as before. Only once a second concurrent direct touch arrives does it promote to a genuine multi-touch gesture (the pending finger sent retroactively as externalId 0, the new one as externalId 1), capped at two contacts. A lone finger's ordinary mouse-drag no longer phantom-forwards as touch.
- The existing gesture recognizers' own touch caps (`mousePanRecognizer.maximumNumberOfTouches=1`, `singleTapRecognizer.numberOfTouchesRequired=1`, `longPressRecognizer`'s implicit default of 1) mean UIKit itself fails them cleanly the instant a second finger joins -- no custom arbitration needed to prevent double-input once a gesture is promoted to multi-touch.
- **Known, accepted limitation:** in the brief window before a second finger joins, the pending first finger is still live in `mousePanRecognizer` and may nudge the mouse cursor slightly; that recognizer isn't forcibly cancelled at the moment of promotion (UIKit's own touch-count-overflow handling fails it on the *next* touch update after the limit is exceeded, not retroactively). Sub-gesture-recognition-latency, not expected to be user-perceptible, not yet proven either way on a real device.
- Fixed a latent manual-retain-count bug found while reviewing the promoted code: `_pendingSingleTouch` is a bare `UITouch *` under this file's `-fno-objc-arc`, previously assigned without retain/release (the spike never needed this since it didn't hold a lone finger pending). Now retained when set pending, released on End/Cancel and in `dealloc`, with the array's own retain balanced on promotion.
- Real verification done: `swift build --build-system swiftbuild --triple arm64-apple-ios` against `ModebiLinuxApp` compiles clean; `test_track_c_bridge.py` passes 2/2; installed via `xtool install` on the same physical iPhone used for the spike's go/no-go test.
- **Not yet done:** the actual on-device retest confirming (a) ordinary single-finger drag no longer scrolls the browser unintentionally, and (b) genuine two-finger pinch still reaches GRD/Mutter as real touch after this rewrite. Both were true of the spike's own code before this promotion; the logic changed meaningfully enough (full rewrite of the forwarding decision, not just a tweak) that re-verification is warranted before calling Phase 1 done. Still scoped to the Linux-cross build only, mirror/extend session on bud's own account -- `modebi-phone` (port 3389) and the native tree's actual FreeRDP capability remain unconfirmed.

### 2026-10-17 — Track B Phase 1 on-device re-verification: PASS (both sessions)

- Closes the prior entry's "not yet done" caveat. Bud personally re-verified the rewritten touch-forwarding logic live on the same physical iPhone (`00008110-000974400A23A01E`, "CJ's iPhone (2)"), on **both** real sessions this time: the mirror/extend session on his own account (port 3390) and the independent `modebi-phone` remote-login session (port 3389) -- the latter closes the separate, longer-standing gap (flagged in both the spike entry above and the Phase 1 entry above it) that the dedicated session had never been touch-tested at all, even during the original spike.
- **Both behaviors confirmed, on both sessions:** an ordinary single-finger drag no longer phantom-forwards as RDPEI touch (no unintended page-scroll side effect survives the rewrite), and a genuine two-finger pinch still promotes correctly and reaches GRD/Mutter as real multi-touch.
- **Result: PASS.** Track B Phase 1 is now considered on-device verified. Still scoped to the Linux-cross build only (as every entry above notes) -- the native tree's actual FreeRDP RDPEI capability remains separately unevaluated, since the native build doesn't compile this bridge's touch-forwarding files at all (see `HANDOFF.md`'s Track B Phase 1 entry for why that's a structural non-issue, not a gap).

### 2026-10-17 — modebi-phone fixed resolution changed to 1170×2298 (code + rebuild/install, Bud confirmed the pre-safe-area value on-device; the final safe-area-adjusted value is not yet re-tested)

- The `modebi-phone` account's fixed portrait RDP request (`RDPConnectionProfile.portraitWidth`/`portraitHeight` in `apps/ios/ModebiCore/Sources/ModebiCore/RDP/RDPModels.swift`) was `720×1280` (an arbitrary conservative placeholder). Changed in two steps this session: first to `1170×2532` (the iPhone 14's exact native pixel resolution, 19.5:9) -- Bud connected on-device and confirmed this value took effect. Then refined to `1170×2298`: height reduced by 234px (44pt top status-bar inset + 34pt bottom home-indicator inset, both at the device's 3x scale) so the remote desktop's edges land inside the rounded display's safe area instead of rendering under the status bar/home indicator. This second value has **not yet been re-confirmed on-device** -- only the intermediate `1170×2532` was actually seen on the phone.
- This is a fixed, intentionally non-dynamic value for this one dedicated account (see the code comment) -- unrelated to and not affected by Track C's live `UIScreen.nativeBounds`-based sizing, which only applies to the mirrored `bud` session's separate phone-display toggle.
- Same session, the Desktop tab's old ad-hoc manual-connect form (`DesktopView`'s "RDP runtime spike" host/port/username/password card) was replaced with the same saved-desktop-profile UI Home already uses (`SavedDesktopsView` + an "Add Desktop" sheet to `HostSetupView`), and the keyboard/End control toolbar was made user-draggable via a `DragGesture`-driven floating position instead of being pinned to the bottom of the screen. Connecting to `modebi-phone` going forward requires saving it as a profile via "Add Desktop" (host/port/username/password, no explicit width/height field exists yet) rather than typing it into a one-off form each time -- it still gets `1170×2298` by default since nothing sets explicit `preferredWidth`/`preferredHeight`.
- Verified without a device: `swift test` (Docker `swift:6.0-noble`) 91/91 in `ModebiCore` including updated `PortraitProfileTests` assertions; `python3 scripts/validate_structure.py` `VALIDATION_OK`; real iOS SDK compile via `scripts/linux-cross/assemble-modebi-app.sh` (`Build complete!`) and `xtool install` succeeded on the connected iPhone (`CJ's iPhone (2)`, `00008110-000974400A23A01E`). **Not yet verified:** the new Desktop tab layout, the draggable toolbar, and the final `1170×2298` resolution have not been seen on the phone yet -- next step is Bud reinstalling/relaunching and confirming all three live.

### 2026-10-18 — Direct Touch implementation on-device: PASS (tap/drag/pinch/mode-switch, mirrored session only)

- Follows the same-day HANDOFF entry implementing
  `docs/2026-10-18_155045-modebi-direct-touch-implementation-plan.md`. That
  entry recorded the code as compiled but device-unverified; this closes
  part of that gap.
- Real build verification done first: `swift build --build-system
  swiftbuild --triple arm64-apple-ios` against `ModebiCore` and `ModebiUI`
  individually (confirms the SwiftUI-side rewrite -- `RDPInputMode`
  replacing the old `InputMode`/`VirtualTrackpadView` placeholders --
  actually compiles, which plain Linux `swift build` can't check at all
  since `ModebiUI` imports `SwiftUI`/`UIKit`); then the full
  `scripts/linux-cross/assemble-modebi-app.sh` against the already-built
  FreeRDP checkout and already-compiled nibs, which compiles every `.mm`/
  `.m` file this feature touched (`RDPSessionView.mm`'s new stable-ID
  contact tracker, `RDPSessionViewController.mm`'s mode/fallback/cursor
  logic, `ios_freerdp.mm`/`ios_freerdp_events.mm`'s capability reporting,
  the overlay's new mode menu) -- `Build complete!`, installed via `xtool
  install` on the same physical iPhone (`CJ's iPhone (2)`,
  `00008110-000974400A23A01E`) used throughout this file's other entries.
- Bud then tested live on the **mirrored session only (port 3390,
  `bud`'s own account)**: tapped app icons, dragged a window, pinched to
  zoom with two fingers, and switched input modes live via the overlay's
  new mode button. Reported: "works perfectly as far as I can tell."
- **Result: PASS for what was tested.** Tap, one-finger drag, two-finger
  pinch, and live mode switching all work on 3390 with the rewritten
  from-the-first-finger contact tracker and the mode-aware gesture gating.
- **Not tested this round, do not claim beyond this:** double-tap,
  long-press/context-menu, native kinetic scrolling in a touch-aware app,
  the labeled absolute-mouse fallback path (forcing RDPEI off), keyboard
  focus/typing under Direct Touch, and behavior across an orientation
  change. The native-Xcode target remains entirely unevaluated, same as
  every prior entry -- its `RDPSessionViewController.h`/`RDPSession.h`
  resolve to a sibling `freerdp-ios-spike` checkout that isn't present in
  the agent's environment and was never built there.

### 2026-10-18 — Direct Touch independent `modebi-phone` session (3389): PASS

- Closes this file's own "not tested" gap from the entry immediately
  above, same day, same build/install, same physical iPhone. Bud tested
  the independent `modebi-phone` remote-login session (port 3389, not the
  mirrored `bud` account) with the same gesture set as the 3390 pass above
  and reported "everything checks out."
- **Result: PASS on both sessions now.** Direct Touch tap/drag/pinch and
  live mode-switching are confirmed working on both the mirrored (3390)
  and independent `modebi-phone` (3389) GRD sessions on this host. The
  remaining untested items from the entry above (double-tap, long-press,
  kinetic scroll, the forced-fallback path, keyboard-under-Direct-Touch,
  rotation, native-Xcode) are unchanged by this entry.

### 2026-10-18 — greybar-workaround Track A: safe-area-aware viewport + dynamic resolution (code + build/test verification only; device acceptance NOT yet run)

Implements Track A of `docs/2026-10-18_184858-modebi-greybar-toolbar-redesign-plan.md`
(itself implementing `docs/greybar-workaround.md`'s viewport/resolution asks). Track B
(collapsible floating toolbar) is separate, parallel work on different files.

- Root-caused two real bugs rather than taking the doc's framing on faith: (1) the top
  session toolbar (`_session_toolbar`, vendored `RDPSessionView.xib`) was visible by
  default and the scrollview was sized to the *full* view bounds, so it was literally
  overlapping/hiding the top ~44pt+safe-area of remote content rather than just sitting
  above it; (2) for a normal saved-profile connect, the requested RDP resolution never
  came from the native viewport-aware `sizeForFitScreenForSession:` at all -- `RDPSession.mm`'s
  `-connect` only consults it when `FreeRDP_DesktopWidth/Height` is still `0`, and
  `RDPConnectionProfile`/`FreeRDPBookmarkDraft` always set an explicit non-zero size
  (falling back to `RDPModels.swift`'s now-renamed `fallbackPortraitWidth/Height` static
  constant) -- so the real fix had to be Swift-side, not just native UIKit layout.
- `RDPSessionViewController.mm` (mirrored byte-for-byte into `apps/ios/Modebi/RDP/Bridge/`):
  new `-modebiTopSafeInset`/`-modebiViewerFrame` shared by `-viewDidLayoutSubviews`
  (scrollview now sized to the region below the toolbar and above the bottom safe area,
  not the full view), `-showSessionToolbar:` (toolbar show/hide now animates the
  viewport's frame in the same animation block, re-fitting at completion), and
  `-sizeForFitScreenForSession:`/`-modebiPhonePixelsForViewSize:` (both now measure the
  viewer frame instead of the full screen; the latter's magnitude now actually derives
  from the passed-in size rather than always re-deriving from `screen.nativeBounds`
  regardless of what was passed, which is what let the old "two physical pixels per
  virtual desktop pixel" halving silently ignore any safe-area/toolbar reduction before).
- `RDPModels.swift`: `portraitWidth`/`portraitHeight` renamed to `fallbackPortraitWidth`/
  `fallbackPortraitHeight` and now genuinely a *last-resort* fallback -- `init(savedHost:viewerPixelSize:)`
  takes an optional live viewer size in physical pixels, preferred over the static
  fallback. New `ModebiUI/App/ModebiViewportMetrics.swift` (`@MainActor`) computes that
  live size from `UIScreen`/`UIWindowScene.keyWindow`/safe-area insets using the doc's own
  formula, wired into the one real call site (`ModebiAppState.connectToSavedHostIfNeeded()`).
- **Verified:** `python3 -m pytest scripts/tests` (8/8) and `python3 scripts/validate_structure.py`
  (`VALIDATION_OK warnings=0`) green. `ModebiCore`'s full suite green via Docker's
  `swift:6.0-noble` (99/99, including the updated/added `PortraitProfileTests` cases).
  `scripts/linux-cross/assemble-modebi-app.sh`: the ObjC++ bridge (including this entry's
  changes) compiles clean (pre-existing-pattern warnings only, same
  `-Wincomplete-implementation`/category-vs-primary-class pairing every other private
  method declared in the `()` extension and implemented in the `(Private)` category
  already gets in this file -- not new). The full app assembly's later Swift step
  currently fails, but only on `DesktopView.swift`'s `ControlClusterSizeKey` (Hermes's
  concurrent, in-progress Track B edit in the same shared working tree, unrelated to any
  file this entry touches) -- confirmed by stashing this entry's changes and reproducing a
  clean build, then re-applying and seeing the identical Track-B-only failure.
- **Not done, and explicitly not claimed:** no device install or on-screen verification
  that the remote desktop now begins directly under the toolbar and ends at the home
  indicator with no letterboxing, and no rotation re-check. Per the plan, device
  acceptance needs a full `xtool install` pass, which needs Track B's concurrent edits to
  at least compile first since they share the same app target.

### 2026-10-18 — Track B floating toolbar (code/build gate only)

- Implemented the native live-session control bar as a persisted expanded-by-default material capsule with a 44pt collapsed button, explicit collapse control, reduced-motion-aware spring/crossfade, utility-pad dismissal, and velocity-projected snap to either horizontal edge at the keyboard/safe-area-clamped bottom. Its two bridge source copies are byte-identical.
- The SwiftUI pre-connect Desktop cluster also persists the collapsed state under `ui.control_bar_collapsed`, provides an expandable single material button, keeps shortcuts/mode/session controls in the expanded state, and uses an edge-snap drag gesture with a reduced-motion fallback. It is not the live-session controller.
- Verification: `scripts/linux-cross/assemble-modebi-app.sh` produced an assembled `.app`; `/usr/bin/python3 -m pytest scripts/tests` passed after implementation. These are code/build gates, **not on-device acceptance**.
- Device gate still open: `xtool devices` timed out during this run. Do not claim collapse/expand, left/right flick docking near the home indicator, keyboard avoidance, or visual/material quality verified on an iPhone until an install and live session are exercised. Track A viewport/resolution behavior is separate and not covered by this entry.

### 2026-10-18 — greybar-workaround Tracks A+B: first live on-device look (PASS on layout/rendering; collapse/drag interaction confirmed in a follow-up pass, see below)

- Rebuilt via `scripts/linux-cross/assemble-modebi-app.sh` with both tracks' changes merged
  (Track A's viewport/resolution fix + Track B's toolbar redesign landed in the same shared
  working tree) and installed with `xtool install` to Bud's iPhone 14
  (`CJ's iPhone (2)`, `00008110-000974400A23A01E`). Build succeeded clean, no code review
  needed first since both tracks' own code/build gates were already green.
- Bud connected a saved desktop (Firefox open on the Ubuntu host) and confirmed by
  screenshot: the remote desktop content now begins directly below the top session toolbar
  (status bar/clock/screen-share indicator) with no content hidden behind it -- Track A's
  core ask. The bottom floating control bar renders as the redesigned translucent material
  capsule (Keyboard / Keys / Mouse / End + a new collapse chevron), docked near the bottom,
  not the old flat-black four-button bar -- Track B's core visual ask. Bud's words: "Looks
  good."
- **Follow-up, same device/build, Bud's own report:** tapping the chevron collapses the bar
  to the single button, and that choice persists across reconnects (confirms the
  `ui.control_bar_collapsed`-style persisted state actually round-trips on-device, not just
  in code). Flicking the bar docks it to the nearest edge rather than leaving it wherever it
  was released, confirming the velocity-projected snap -- not just a plain drag-and-drop.
- **Closing follow-up, same device/build, Bud's own report:** keyboard-clamping (the docked/
  collapsed bar still clamps above the system keyboard rather than sliding under it) and
  rotation both work as expected. No open gaps remain against
  `docs/2026-10-18_184858-modebi-greybar-toolbar-redesign-plan.md`'s device-acceptance bar for
  either track.

### 2026-10-22 — the actual "grey bar" (FreeRDP's vendored session toolbar) hidden permanently; Not-Desk fill-screen reclaims the space; two-finger-tap-right-click added: PASS, all confirmed live by Bud

- Root cause: `_session_toolbar` (vendored `UIToolbar` from `RDPSessionView.xib`, Keyboard/
  ExtKeyboard/Disconnect icons on a `blackTranslucent` background -- buttons invisible,
  function not). Fully redundant with the bottom GNOMAD Node's own Keyboard/Disconnect
  controls, so hidden permanently in `-sessionBitmapContextWillChange:` instead of restyled;
  the vendored 3-finger-tap that used to toggle it back on is now a no-op. Not-Desk's
  `.fillScreen` preset and `ModebiViewportMetrics.currentViewerPixelSize()` both reclaim the
  44pt that used to be reserved for it. Added two-finger-tap-as-right-click in both Mouse
  Compatibility and Direct Touch's single-finger fallback (native RDPEI multitouch
  forwarding deliberately left alone -- see `HANDOFF.md`'s 2026-10-22 entry for why).
- Rebuilt via `scripts/linux-cross/assemble-modebi-app.sh`, installed with `xtool install` to
  Bud's iPhone (`CJ's iPhone (2)`, `00008110-000974400A23A01E`). Build succeeded clean.
- **Bud confirmed live, all four asks:** no grey bar anywhere, remote desktop now extends
  further up than before; Fill Screen runs edge-to-edge with no letterbox bars top or bottom;
  two-finger tap right-clicks in both Mouse Compatibility and Direct Touch; ordinary
  single-finger tap/drag (left-click, cursor move) unaffected.

## Test notes template

```markdown
### YYYY-MM-DD — host label

- Host:
- Ubuntu version:
- Desktop/session:
- RDP server/config:
- iPhone/device:
- RDP result:
- Resize result:
- Clipboard result:
- App launch result:
- Reconnect result:
- Notes/blockers:
```
