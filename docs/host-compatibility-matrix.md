# Host Compatibility Matrix

This matrix is the source of truth for host/session claims. Do not claim support without a tested row.

| Ubuntu | Desktop | Display server | RDP server | Session type | Dynamic resize | Clipboard | App launch visible in RDP | Status | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 24.04 LTS | GNOME | Wayland | GNOME Remote Desktop | mirrored | TBD | TBD | TBD | untested | first target |
| 24.04 LTS | GNOME | X11 | xrdp | independent | TBD | TBD | TBD | untested | fallback target |
| 26.04 LTS (potna) | GNOME (GRD) | unknown for served RDP session | GNOME Remote Desktop, `*:3390` | unknown (mirrored vs independent unverified) | not attempted (letterbox/scale implemented instead; see 2026-10-15 rotation entry) | untested | **verified 2026-10-15**: companion-launched app confirmed visible live in the Modebi app's own Desktop tab, not just host-side `pgrep` | partial: NLA+GFX device connect/input, certificate gate, background/reconnect, rotation/scale, companion process launch, and now app-launch-visible-in-session all verified | Physical iPhone 14 (`iPhone14,7`): connect/redraw, click, typing, End; certificate unknown/changed refuse+trust verified 2026-10-15; background disconnect/foreground reconnect and bounded-retry/Retry-button verified 2026-10-15; rotation scale-to-fit verified 2026-10-15; 2026-10-15 end-to-end companion flow: real pairing from the iOS app, tapped Calculator in the Home grid, companion launched `gnome-calculator` on potna, app auto-connected RDP using the saved profile/Keychain password, and Calculator was visibly rendered in the Desktop tab -- closing the one gap every earlier entry in this row flagged as unconfirmed. Clipboard and display/session classification remain unproven. |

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
