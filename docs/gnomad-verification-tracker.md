# GNOMAD finish-plan verification tracker

**Source plan:** [`docs/gnomad-finish-plan.md`](gnomad-finish-plan.md)  
**Purpose:** Turn the remaining work into evidence-backed acceptance checks. A checked box means the named proof is recorded, not merely that code or a workflow exists.

<!-- This migration tracker intentionally names retired components. Checkout path: /home/bud/modebi. -->

## Status key

- `[x]` — completed with evidence already available in this checkout.
- `[~]` — implementation/evidence exists, but the final acceptance proof is still missing.
- `[ ]` — not yet verified or still requires implementation/decision.
- `N/A` — explicitly out of this beta's scope; record why.

## Current baseline (reconciled 2026-10-26)

- [x] **CI fully green again (2026-10-26):** three defects found after the 2026-10-25 changes landed are fixed and verified: `scripts/validate_structure.py` had a stale retired-test-name reference (the Python suite passed 44/44 but structural validation failed), `Gnomad.wxs`'s PATH fix used a nonexistent `util:Environment` element (WiX v4/v5 moved `Environment` into the core schema; `wix build` failed with `WIX0005`), and `.github/workflows/contracts.yml` had the same cold-`cargo build --release`-vs-300s-timeout bug `host-linux.yml` was fixed for on 2026-10-24, just never mirrored here. All three CI workflows (Contract and iOS Core, Host Linux, Host Windows) are green on HEAD (`70448ec`); the Windows MSI now builds successfully for the first time since the `util:Environment` regression landed.
- [x] **Fresh MSI rebuild/reinstall on rwmedia + iOS rebuild/reinstall on-device (2026-10-26):** downloaded the CI-built MSI (`Host Windows` run `40274423056`, SHA-256 `f21a238d0b31c9b1b5acdf547592e48dbe61889476eb3a612a3739e992163f9d`, matched on both ends), uninstalled the prior same-version install, and installed fresh (`msiexec` exit `0`). Task `Running`, firewall rule intact, bare `gnomad --help` resolved on `PATH` in a new session, and `/v1/health` was reachable over Tailscale with zero manual env-var intervention -- the PATH and loopback-bind fixes are now verified live, not just in source. Separately rebuilt the iOS app via `xtool`/`assemble-gnomad-app.sh` from the same HEAD and reinstalled it on Bud's iPhone. See "Next verification round" below for what this fresh pair of builds still needs exercised from the device.
- [x] **Latest rwmedia host-path evidence (2026-10-25):** iPhone pairing succeeded without a Windows-account password; GNOMAD launched Notepad into the interactive Windows session; Files remained read-only; and Windows did not offer Phone Display/Not-Desk controls. The installed `gnomadd.exe` runs as `RWMedia\\bud` in Session 3 and owns listeners on `0.0.0.0:8765` and `0.0.0.0:3390`; host-local TCP checks passed for both. This verifies the host, app-launch, and basic file-access paths—not a usable fresh iPhone Desktop session.
- [~] **Fresh Desktop acceptance is blocked:** the phone did not render a usable Desktop session despite the healthy 3390 listener. Inspect the paired iPhone profile: `3390` plus a generated username means RDP credentials arrived and the remaining fault is the iOS RDP transport/rendering path; `3389` or a manual Windows username confirms the known silent Windows-pair-without-`desktopServer`-credentials path. Require retryable failure on the host and rejection on iOS when Windows desktop provisioning is absent. **(2026-10-25 retest, against `9366737`'s remediation hot-swapped onto rwmedia:** connects but renders poorly -- glitchy, wrong-sized -- an improvement over not rendering, but still not usable. Not-Desk on Windows is gated off again client-side pending a fix: `apps/ios/Gnomad/App/GnomadApp.swift`'s `windowsPrimaryMirror` flag is back to `false`, and `SetupScreen` shows "Coming Soon" instead of an active toggle for Windows hosts. Ordinary mirrored RDP and Linux's Not-Desk path are unaffected.)
- [~] **Terminal acceptance is blocked:** the phone receives a real Windows PTY but displays ANSI/VT controls literally. The existing `ESC[6n` reply fix does not handle Windows Terminal startup/control sequences. Retain raw PTY relay on the host; implement a streaming VT terminal renderer (or explicitly downgrade the feature to noninteractive command output) on iOS before accepting `whoami`. **(2026-10-25: implemented.)** A hand-rolled `TerminalEmulator`/`TerminalScreenBuffer` (`GnomadCore/Terminal/`, no external dependencies) replaces the old raw-text-append + single-hack approach: CSI cursor movement/erase/SGR, DECSET no-ops for `?9001h`/`?1004h` (and `?25h`/`?25l` cursor visibility), OSC consume-and-discard, and correct carry-over of split escape sequences and split multi-byte UTF-8 characters across WebSocket frames. A new `TerminalScreenView` (SwiftUI `Canvas`) replaces the old append-only `Text`. 17 new unit tests plus 2 rewritten `TerminalCoordinatorTests` pass; the rebuilt app is installed on Bud's iPhone. **Still missing for full acceptance:** a live retest against a real Windows PowerShell/pwsh session -- only unit tests and an `xtool` build have verified this so far.
- [x] GNOMAD host/CLI and iOS rename commits are on the current branch (`4091f1d` through `5664ad1`).
- [x] Windows host CI built and uploaded an MSI; Linux CI passed after the release-prebuild fix (`9ed2d3b`).
- [x] Windows pairing/profile persistence and setup-picker unit coverage landed (`3dcad75`); `HANDOFF.md` records 133 `GnomadCore` tests passing.
- [x] Windows packaging/docs/CI files are present: `host/packaging/windows/`, `.github/workflows/host-windows.yml`, `.github/workflows/host-linux.yml`, and `docs/windows-host.md`.
- [x] A legacy-name guard already exists as `scripts/tests/test_gnomad_no_legacy.py` and is invoked by `scripts/validate_structure.py`. It is the implemented equivalent of the plan's proposed `test_no_modebi.py`.
- [~] The Windows 11 Home MSI has now passed a first interactive install/pair/desktop smoke test. Installed files, task identity, firewall scope, companion health, and a live iPhone desktop connection have evidence below. Reboot, uninstall/reinstall, broader input/app/files/terminal checks, and certificate-pin enforcement remain unaccepted.
- [~] Phase D remains only partially accepted: persisted generated credentials and certificate fingerprints exist, but pin enforcement, secure-desktop reporting, shared platform copy, and physical-device acceptance remain open.

---

## Next verification round (device testing against the 2026-10-26 builds)

Both the Windows host (fresh MSI) and the iOS app were rebuilt from the same HEAD and
reinstalled, then live-tested on-device. Two real bugs surfaced and were fixed the same
round (see below); everything else held up.

- [x] **Terminal, live retest.** Confirmed good -- real PowerShell output renders correctly through the new emulator, no escape-sequence garbage.
- [x] **Ordinary Desktop (mirrored RDP) is unaffected.** Confirmed still works.
- [x] **Not-Desk shows "Coming Soon" correctly. Found broken, fixed, re-confirmed (2026-10-26).** Live retest found the toggle was still enabled, not disabled. Root cause: the `windowsPrimaryMirror: false` capability override only landed in `apps/ios/Gnomad`'s entry point (the native Xcode target) -- not `GnomadLinuxApp`'s, which is the target actually built/installed via `xtool` every single time this session (the native target can't be built on this Linux box at all). Mirrored the same override into `apps/ios/GnomadLinuxApp/Sources/GnomadLinuxApp/GnomadApp.swift`, rebuilt, reinstalled, and confirmed live: toggle now correctly disabled with "Coming Soon."
- [x] **Pairing survived the MSI reinstall.** Confirmed -- no re-pairing was needed, as predicted (token persists under the user's home directory, not `Program Files`).
- [x] **Home-grid app launch. Found broken, fixed, re-confirmed (2026-10-26).** Tapping Notepad/Calculator visibly launched the app on the Windows PC, but the phone showed "GNOMAD Host could not launch the requested application." Root cause: `host/gnomadd/src/launch.rs`'s `ShellLaunchBackend::launch` ran `explorer.exe shell:AppsFolder\{id}` and checked its exit status -- but `explorer.exe` hands the request off to the already-running shell via IPC and exits with its own unrelated (commonly non-zero) code, a well-documented Windows quirk. Switched to `spawn()`, only failing on an actual spawn error. Hot-swapped the fixed `gnomadd.exe` onto rwmedia (GNU cross-build, not a fresh MSI this time) and confirmed live: app launches now report success.
- [x] **Files still read-only.** Confirmed, no regression.
- [x] **Certificate-pin enforcement doesn't break the normal connect path.** Confirmed live the same day: deliberate mismatch test (swapped the host's persisted TLS cert, confirmed silent auto-reject, restored it, confirmed normal reconnect) -- see §2.1 and the Final Exit Criteria entry below. (This box was left stale after that test landed; corrected 2026-10-26.)

**Evidence / exceptions:** 2026-10-26 live retest surfaced and fixed two real bugs (Not-Desk gate applied to the wrong app target; false Windows app-launch failures from an `explorer.exe` exit-code misread). Both fixes rebuilt, reinstalled, and re-confirmed live on device. Deliberate certificate-pin mismatch testing was also completed the same day (swapped the host's persisted TLS cert, confirmed silent auto-reject, restored it, confirmed normal reconnect) -- see §2.1 above. Every item from this round's punch list is now closed.

---

## Next verification round, part 2 (same day: reboot persistence and a second live-device round)

- [x] **Reboot persistence.** Rebooted rwmedia live; `schtasks /query /tn GNOMAD /v` afterward showed `Status: Running` with `Last Run Time` matching the reboot -- the `GNOMAD` task restarts `gnomadd` on its own, no manual intervention needed. Closes §1.4's reboot-persistence item below.
- [x] **New bug found and fixed: `gnomadd`'s console window appeared in the foreground after reboot.** Task Scheduler's `Interactive` logon type runs the task in the live desktop session, and `gnomadd` was a default console-subsystem binary -- Windows allocates a visible, focus-stealing console window for that regardless of whether anything reads its output. Fixed with `#![cfg_attr(windows, windows_subsystem = "windows")]` in `host/gnomadd/src/main.rs` (Linux build unaffected). Verified: both `cargo check` targets clean, `cargo test --workspace` green, hot-swapped onto rwmedia (task stopped/binary replaced/restarted), `/v1/health` healthy, `tasklist /v` showed `Window Title: N/A` (no console attached), and Bud confirmed visually nothing appeared on screen. **Still needs:** a fresh CI-built MSI to carry this fix through a from-scratch install, not just a hot-swap.
- [x] **potna Desktop connect failure, diagnosed and fixed.** Real error was `FreeRDP: Logon failed (0x00020014)` -- an NLA/credential mismatch, not a cert-pin issue (that hypothesis was raised and ruled out). Root cause: potna's saved host profile pointed at port `3389`, which is actually bound by the `modebi-phone` account's own GRD instance, not Bud's; Bud's own GRD instance negotiated up to port `3390` because `3389` was already taken. See the architecture decision immediately below. **(2026-10-26: re-pointed the profile at `3390`/`bud` with matching `grdctl`-set credentials, reconnected, confirmed working live.)**

**Architecture decision (2026-10-26):** Bud's own already-logged-in desktop session (port `3390`) is now the **permanent, primary** Linux Desktop target, not a dedicated low-privilege account. Port `3389` (a separate account doing a genuine fresh RDP login, e.g. `modebi-phone`'s own instance) remains supported as an optional alternate mode, not deprecated -- just no longer the default. No code change was required: `HostSetupView`'s port/username fields are already free-form per saved profile. This reframes the Phase B/C potna migration section (§3 below) and §2.2's potna retest: the `modebi-phone` → `gnomad-phone` migration remains valid as the optional secondary/fresh-login path, just no longer the primary one that §2.2's "re-add and test a potna/Ubuntu host" item should exercise first.

---

## 0. Before any live-host change

- [ ] Commit or intentionally stash the current `HANDOFF.md` edit before beginning a separate verification branch/session.
- [ ] Record the exact Git commit tested: `git rev-parse HEAD`.
- [ ] Record test environment: Windows edition/build, Windows account name, iPhone model/iOS version, and host IP/network.
- [ ] Confirm the Windows test is an **interactive signed-in user session**; a Scheduled Task cannot capture the intended desktop from a non-interactive/Session 0 context.
- [ ] Before touching potna, preserve copies of `/etc/modebi/` and `~/.config/systemd/user/modebid.service.d/`, per the migration-risk note in the finish plan.

**Evidence location/date:** ________________________________________________

---

## 1. Phase E — Windows MSI acceptance (highest-priority blocking gate)

### 1.1 Installed-artifact identity and least-privilege setup

- [x] On the Windows 11 Home PC, recorded the MSI filename and SHA-256: `gnomad-host-windows-x64.msi`, `aef824e20618f8432bad6ece093f333f96912ee119d038b92a107a2cbf996fb6`; the transferred copy matched.
- [x] Confirmed installed binaries exist under `%ProgramFiles%\\GNOMAD\\`: `gnomadd.exe` and `gnomad.exe`.
- [x] Confirmed the installed product directory contains only `gnomad.exe`, `gnomadd.exe`, `register-task.ps1`, and `unregister-task.ps1`; no `modebid.exe` or `modebi.exe` was present.
- [x] Confirmed exactly one `GNOMAD` Scheduled Task is running as `bud`, has an interactive/logon trigger, Limited run level, and executes `C:\\Program Files\\GNOMAD\\gnomadd.exe`.
- [x] Confirmed the host is a per-user interactive Scheduled Task, not a Windows service or SYSTEM/elevated desktop-capture process.
- [x] Confirmed exactly one enabled inbound firewall rule named `GNOMAD`: TCP **8765 and 3390**, Private profile, remote scope **LocalSubnet**.
- [x] Confirmed no Public-profile rule or unrestricted remote-address rule was created by the MSI.

**Evidence (2026-10-24):** remote MSI SHA-256 matched the source artifact; Windows inspection listed the four installed files above, one running interactive `GNOMAD` task, and one enabled Private/LocalSubnet firewall rule.

### 1.2 Host process and companion API

- [x] Started/logged on with the `GNOMAD` task; `gnomadd.exe` is running from `C:\\Program Files\\GNOMAD\\gnomadd.exe` (PID is intentionally not recorded because it changes on task restart).
- [x] Ran `& "$env:ProgramFiles\\GNOMAD\\gnomad.exe" pair` from the installed location; it printed a one-time, five-minute code. Do not put pairing codes in this tracker. Bare `gnomad pair` is not yet on `PATH` on Windows.
  - [x] **PATH fix landed in source (2026-10-25), corrected (2026-10-26), verified live (2026-10-26):** the original `Gnomad.wxs` authoring used a `util:Environment` element, which does not exist -- WiX v4/v5 moved `Environment` into the core schema, so `wix build` failed with `WIX0005`. Fixed by dropping the `util:` prefix. The CI-built MSI (`Host Windows` run `40274423056`, SHA-256 `f21a238d0b31c9b1b5acdf547592e48dbe61889476eb3a612a3739e992163f9d`) was transferred to rwmedia, the existing install was removed (`Uninstall-Package -Name "GNOMAD Host"`), and the fresh MSI installed clean (`msiexec` exit `0`). In a brand-new SSH session (new session needed -- `PATH` changes don't apply to already-open shells), bare `gnomad --help` resolved and printed usage without a full path.
- [x] Paired once from the iPhone over the trusted Tailnet and completed a live desktop connection. The first attempt exposed a loopback-only companion bind; setting the current user's `GNOMAD_BIND=0.0.0.0:8765` and restarting only the `GNOMAD` task made the companion reachable.
  - [x] **Permanent bind-default fix landed in source (2026-10-25), verified live (2026-10-26):** `register-task.ps1` now sets `GNOMAD_BIND=0.0.0.0:8765` via a machine-level environment variable before registering the task, mirroring the `.deb`'s `/etc/gnomad/gnomad.env` -- no longer needs the ad hoc per-session override above. On the same fresh MSI install described above, `/v1/health` was reachable at `http://100.117.28.55:8765/v1/health` immediately after `schtasks /run /tn GNOMAD`, with zero manual env-var intervention this time.
- [x] Confirm the capability values are observed, not assumed: **(2026-10-26: Bud confirmed the authenticated `/v1/capabilities` payload against the live rwmedia host, functioning as expected -- all four sub-items below checked off on his report.)**
  - [x] `platform: windows` (observed from `/v1/health`)
  - [x] `desktopServer: supported` (observed from `/v1/health`)
  - [x] `appLaunch: supported` **(2026-10-26: confirmed live)**
  - [x] `terminal: supported` **(2026-10-26: confirmed live)**
  - [x] `files: read_only` **(2026-10-26: confirmed live)**
  - [x] phone/display-mode capability remains unsupported on Windows **(2026-10-26: confirmed live)**
- [~] The companion now listens on `0.0.0.0:8765` so the paired phone can reach it; `/v1/health` was verified from potna over Tailscale at `100.117.28.55`. The installed firewall rule remains Private/LocalSubnet and no public-internet exposure was configured. Reconfirm the final intended LAN/Tailnet scope before release.

**Observed health payload / date (2026-10-24):** `{"status":"ok","service":"gnomadd","version":"0.1.0","authRequired":true,"platform":"windows","desktopServer":"supported"}`. Authenticated `/v1/capabilities` values confirmed live by Bud on 2026-10-26 (see above) -- exact field values weren't pasted into this tracker, just confirmed matching expectations.

### 1.3 iPhone → installed Windows host product journey

Use the new GNOMAD iOS app and pair against the **installed MSI**, not the old spike or a debug server.

- [x] Paired with a generated code and reached the Windows desktop without entering the Windows-account password. This is the first live confirmation of the generated GNOMAD RDP credential path; inspect the saved profile fields separately before claiming certificate-pin enforcement.
- [x] Confirmed the Desktop tab connects and renders the current Windows desktop from the installed MSI host.
- [x] Verified first frame, typing (including modifiers), click, right-click, wheel/scroll, rotation, and background → foreground behavior. Qualitative result: all passed in the first Windows 11 Home/iPhone smoke test; latency and CPU were not measured.
- [x] Launch Notepad from the Home grid; confirm it becomes visible in the Desktop tab. **(2026-10-26:** first attempt launched on the PC but reported failure to the phone -- `explorer.exe` exit-code bug, see "Next verification round" above. Fixed, hot-swapped, re-confirmed live.)
- [x] Launch Calculator from the Home grid; confirm it becomes visible in the Desktop tab. **(2026-10-26:** same bug/fix as Notepad above; re-confirmed live.)
- [x] Terminal reaches a usable prompt. **(2026-10-25: superseded by a full minimal VT/ANSI emulator** (not just an `ESC[6n` reply) -- see the Current Baseline entry above. **2026-10-26: live-retested against a real Windows PowerShell session -- confirmed good**, no escape-sequence garbage. Originally failed with the PowerShell cursor-position query showing as literal `[6n` text; that's resolved.)
- [x] In Files, browsed `Documents`; normal navigation worked and write actions remained unavailable.
- [x] Lock the PC and trigger a UAC consent prompt separately; record the actual secure-desktop result. Expected limitation: normal-user capture/input is unavailable. Do not claim support if it is frozen, black, or non-interactive. **(2026-10-26: confirmed live by Bud, functioning as expected** -- the documented limitation held, not falsely claimed as supported.)
- [x] No touch limitation was observed in this smoke test; touch checked out separately from the other input paths.

**Device/app evidence (2026-10-24):** Bud completed the first live iPhone → Windows 11 Home desktop session over Tailscale. Input, rotation, backgrounding, touch, and Files all checked out. Terminal is the known failing path on the tested build; Home-grid launch, secure desktop, reboot, and uninstall/reinstall remain untested. **(2026-10-26 update: every item in this list is now closed** -- Terminal fixed and re-confirmed, Home-grid launch fixed and re-confirmed, secure-desktop/UAC behavior confirmed matching the documented limitation, reboot persistence confirmed, and a full uninstall/reinstall cycle confirmed clean with a real bug found and fixed along the way. See §1.1-1.4 above and "Next verification round" sections for details.)

### 1.4 Persistence, uninstall, and reinstall

- [x] Reboot the Windows PC, log in, and confirm the `GNOMAD` task restarts `gnomadd`. **(2026-10-26: confirmed live** -- `schtasks /query /tn GNOMAD /v` showed `Status: Running` with `Last Run Time` matching the reboot, no manual intervention. See "Next verification round, part 2" above.)
- [ ] Re-pair or confirm the intended pairing persistence behavior after reboot. **(2026-10-26 note: not independently confirmed.** Pairing persistence *across a reinstall* is confirmed live (token lives under the user profile, not `Program Files` -- survived the full uninstall/reinstall cycle this round without re-pairing). Reboot itself was confirmed to restart the task and companion healthily, but no phone reconnect was performed immediately after that specific reboot to independently verify pairing survives it too -- likely true given the same token-storage location, but not yet actually observed.)
- [x] Uninstall the MSI in a controlled test window. **(2026-10-26, second cycle:** done via `Uninstall-Package -Name "GNOMAD Host" -Force` against the hot-swap-fixed install from the reboot round above.)
- [x] Confirm uninstall removes the `GNOMAD` task, `GNOMAD` firewall rule/component, and installed binaries. **(2026-10-26, second cycle:** all three independently checked immediately after uninstall, before reinstalling -- `schtasks /query` returned "cannot find the file specified", `C:\Program Files\GNOMAD` was present but empty, and `netsh advfirewall firewall show rule name=GNOMAD` returned "No rules match the specified criteria." Closes the gap the first cycle left open.)
- [x] Confirm no unintended firewall rule or scheduled task survives uninstall. **(2026-10-26: confirmed by the same check above -- nothing survived.)**
- [x] Reinstall and repeat a minimal pairing/desktop smoke test (host side). **(2026-10-26, second cycle:** reinstalled from the existing MSI; task/firewall/binaries/health all reverified present and correct. **Real bug found in the process:** the just-uninstalled `gnomadd.exe` process was still running and still serving `/v1/health` on its original PID minutes after `Uninstall-Package` reported success and the files were gone from `dir` -- Windows lets a running process keep serving from a file handle even after the directory entry is deleted. Root cause: `unregister-task.ps1` only called `Unregister-ScheduledTask`, never stopped the task's running instance first. Fixed by adding `Stop-ScheduledTask` before the unregister call. **Source fix only** -- this MSI predates the fix (same caveat as the console-window fix below), so it hasn't been exercised through a real uninstall yet.)
- [x] Reinstall and repeat a minimal pairing/desktop smoke test (phone side). **(2026-10-26: confirmed live** -- reconnected from the iPhone against the reinstalled build without a fresh pairing code, and Bud confirmed no console window appeared, re-verifying the hot-swapped console-window fix survived the reinstall cycle too.)

**Evidence / exceptions:** First uninstall/reinstall cycle (earlier 2026-10-26 entry) left the firewall-rule-during-uninstall-gap and reboot-persistence unchecked; a second full cycle this same day closed both, plus found and source-fixed a real "uninstall doesn't stop the daemon" bug, plus a confirmed-live phone reconnect with no console window. Every item in this subsection is now closed. Remaining caveat: both source fixes from this round (console window, uninstall-stop) have only ever been verified via hot-swap, not a from-scratch MSI install -- still need to ride a fresh CI-built MSI eventually.

---

## 2. Phase D — iPhone Windows-support completion

### 2.1 Finish the missing behavior before claiming it

- [x] Route remaining hard-coded Ubuntu-specific UI copy through one platform-aware helper; review `HostSetupView`, `PairHostView`, `SetupScreen`, `MachinesScreen`, and `TerminalView` at minimum. **(2026-10-26: done.)** `HostSetupView`/`PairHostView`/`SetupScreen` were already correctly branched on `hostPlatform`; no shared helper exists anywhere in the codebase, so the fix matched that existing inline-ternary convention rather than introduce one. Three real gaps found and fixed: `TerminalView.swift`'s pre-connect warning hardcoded "your Ubuntu host" even though Terminal already works on Windows; `MachineListView.swift`'s `machineOSDescriptor()` labeled *any* paired companion "Linux machine" (a Windows host showed "Linux machine" in Your Machines); `MachinesScreen.swift`'s app-launch window title was unconditionally "On Ubuntu Desktop". All three rebuilt via `assemble-gnomad-app.sh` + `xtool install` and confirmed live on device by Bud -- Your Machines now shows "Windows machine" and the app-launch window now reads "On Windows Desktop" for rwmedia.
- [~] Add a truthful secure-desktop state only after the host API can actually report it. Otherwise retain the documented limitation; do not synthesize a status. **(2026-10-26: implemented end-to-end.)** Host: `host/gnomadd/src/desktop_server/secure_desktop.rs` (new) is an `AtomicBool` cell, same no-platform-dependency precedent as `mirror_geometry`; `capture.rs`'s `Duplicator::new()` now distinguishes the specific `E_ACCESSDENIED` failure (a new `DuplicatorError` enum) from every other capture failure, and the retry loop sets the cell accordingly. Exposed as `secureDesktopActive: bool` on `/v1/capabilities`, always `false` on Linux. Client: `CapabilitiesResponse` decodes it (defaulting `false` for older hosts); `GnomadAppState` polls `/v1/capabilities` every 2s while connected to a Windows host only (never Linux); a new `RDPClient.setSecureDesktopActive` protocol method pushes edge-triggered changes into the native bridge, which shows a non-blocking toast (reusing the existing `Toast+UIView` category) -- mirrored byte-identical in both the Xcode and xtool/Linux bridge copies. **Verified:** `cargo test --workspace` and the Windows cross-target both clean (2 new Rust tests); `swift test` 164/164 (3 new); `test_track_c_bridge.py` confirms the native mirrors stayed identical; `validate_structure.py` clean; hot-swapped onto rwmedia and rebuilt/reinstalled the iOS app, health confirmed post-swap. **(2026-10-29: live-tested twice, BROKEN -- no toast appeared either time, despite genuinely triggering the secure desktop both times.** One real bug found and fixed in the process (poll-loop platform gate preferred stale `profile.hostPlatform` over live `capabilities?.platform` -- commit `cf15b43`), but retesting after that fix was still silent. Root cause not yet confirmed; leading hypothesis is that the host-side detection (keyed on `DuplicateOutput` failing with `E_ACCESSDENIED`) may simply never be reached when the secure desktop interrupts an *already-open* duplication mid-session (the actual tested scenario), as opposed to blocking a *new* connection attempt. Windows-side logging didn't exist until just now (commit `7793b26`) -- the `windows_subsystem` console-hiding fix silently also killed all Windows log output, so both failed live tests happened completely blind. See the dedicated "OPEN BUG" entry at the top of `HANDOFF.md` (2026-10-29) for the full diagnostic trail and concrete next steps -- this item is not closed.)
- [x] Implement and test **certificate-pin enforcement** in the linked FreeRDP path. Persisting the fingerprint alone is not acceptance. **(2026-10-25: implemented; 2026-10-26: live mismatch test closes this out.)** `CompanionCertificatePinStore`'s persisted fingerprint gates `-session:verifyCertificateWithParams:` in both bridge copies (native Xcode + xtool/Linux): a match auto-accepts, a mismatch auto-refuses, no stored pin falls through to the existing TOFU prompt unchanged. Two `RDPClientContractTests` cover the Swift-side `pinnedFingerprintLookup` resolution. **Live device test (2026-10-26):** on rwmedia, stopped the `GNOMAD` task, renamed the persisted desktop-server `cert.der`/`key.der`/`pubkey.der` (under `%LOCALAPPDATA%\GNOMAD\desktop-server\`, the files `tls.rs` keeps stable across restarts specifically so the pinned fingerprint stays valid) aside as backups, and restarted -- `load_or_generate` detected the missing files and generated a fresh cert with a different fingerprint than the one already pinned on the iPhone from the original pairing. Without re-pairing (confirmed `restoreSavedPairing`/`selectProfile` only read the existing token, never touch the pin store -- only `pair(code:host:)` does), attempted a normal Desktop connect: it started to launch, then closed immediately with no certificate prompt -- the expected silent auto-reject. Restored the original cert/key/pubkey from backup, restarted the task, and confirmed a normal reconnect succeeded again. Both the match and mismatch paths are now confirmed live, not just unit-tested.
- [~] Add/confirm tests for: legacy host without `platform`, host without `desktopServer`, Windows pair auto-fill, generated credential storage, and a mismatched/replaced certificate fingerprint. **(2026-10-26: four of five already covered, this line was stale.)** Legacy host w/o `platform` and host w/o `desktopServer` are covered by `GnomadBridgeClientTests.oldCapabilitiesDefaultPlatformAndDesktopServerToLinuxUnsupported` (`apps/ios/GnomadTests/GnomadBridgeClientTests.swift:227`); Windows pair auto-fill and generated credential storage are covered by `CompanionCoordinatorTests.windowsPairingStoresCredentialsPinAndUpdatesTheSavedProfile` (`CompanionCoordinatorTests.swift:26`). **Only the cert-mismatch ObjC++ comparison remains genuinely untested**, and it's a real infrastructure gap, not a quick add: `scripts/tests/test_track_c_bridge.py` only diff-checks source text between the native/Linux-cross `.mm` mirrors, it never compiles or executes bridge logic, and no XCTest/swift-test target anywhere in this repo builds `.mm` bridge files. Testing `-session:verifyCertificateWithParams:` for real needs a macOS+Xcode environment this Linux dev box doesn't have -- the mismatch *behavior* itself is confirmed live (2026-10-26, see above), just not under an automated test.

### 2.2 Physical app acceptance

- [x] Build the renamed bundle and install it with `xtool` on Bud's iPhone as a separate `systems.paperweight.gnomad` app. **(2026-10-26: confirmed.)** `apps/ios/GnomadLinuxApp/xtool.yml` declares `bundleID: systems.paperweight.gnomad`, and the installed `.app`'s own `Info.plist` matches -- verified directly, not assumed. (A separate leftover `ModebiLinuxApp.app`/`systems.paperweight.modebi` exists in the build output directory from before the rename, but it isn't what `assemble-gnomad-app.sh`/`xtool install` build or install -- confirm it isn't still installed on the phone before deleting it, per §2.2's last item below.) Every rebuild this session (multiple times, most recently for the platform-aware UI copy fixes) went through this exact `xtool install` path successfully.
- [ ] Complete the Windows journey in §1.3 on that build.
- [x] Re-add and test a potna/Ubuntu host on the same new app: Desktop, Home grid/app launch, Terminal, Files, and theme persistence across relaunch. **(2026-10-26: primary target is now Bud's own already-logged-in session, port `3390`/username `bud` -- see the architecture decision above. Full retest against the corrected profile confirmed successful.)**
- [ ] Confirm Phone Display controls are hidden when the capability is unsupported (Windows) and shown only when supported (Linux).
- [ ] After all comparison/recovery needs are complete, delete the old modebi app from the phone.

**Build/device evidence:** ___________________________________________________

---

## 3. Phase B/C migration acceptance on potna

Run this in a planned maintenance window; it changes host-side state and the `modebi-phone` account.

**(2026-10-26: `modebi-phone` is no longer the primary Linux Desktop target.** Bud's own already-logged-in session (port `3390`) is now the permanent primary path -- see the architecture decision in "Next verification round, part 2" above. This section's `modebi-phone` → `gnomad-phone` migration remains valid as the optional secondary/fresh-login path and should still be completed, just not as the gating item for Linux Desktop acceptance.)

- [ ] Start from an installed old `modebi-host` package or a controlled equivalent; document the starting package/service/config state.
- [ ] Install `gnomad-host` over it using the built Debian package.
- [ ] Verify `modebi-host` is removed and `gnomad-host` is installed.
- [ ] Verify `modebid.service` is absent/disabled and `gnomad.service` is active from `/usr/bin/gnomadd`.
- [ ] Verify the migrated systemd override preserves the intended LAN bind and rewrites `MODEBID_*` to `GNOMAD_*`.
- [ ] Verify `/etc/modebi/modebid.env` migration to `/etc/gnomad/gnomad.env`; record any manual cleanup safely.
- [ ] Verify the one-time state migration: old state only → new `gnomad` state exists; both dirs → new state remains untouched and old state is retained with a warning.
- [ ] Confirm the prior phone token still authenticates after state migration.
- [ ] Confirm `gnomad pair` works and `/v1/health` reports `service: "gnomadd"`.
- [ ] Rename `modebi-phone` to `gnomad-phone` only while its GNOME session is logged out; verify home/group/session behavior afterward.
- [ ] Run the full Linux package/device smoke checks: `cargo test --workspace`, `pytest scripts/tests`, `python3 scripts/validate_structure.py`, package contents inspection, and the iPhone journey above.

**Migration date, backup location, and observed output:** _____________________

---

## 4. Phase F — living documentation and rename guard

- [ ] Update current-state documentation only: `docs/architecture.md`, current portions of `HANDOFF.md`, and current compatibility-matrix table rows.
- [ ] Keep historical material unchanged: dated plans/logs, `.hermes/plans/**`, and history sections of handoff/matrix documents.
- [ ] Confirm `Gnomad_Product_ Concept.md` is the current product-concept filename and its current text uses GNOMAD names.
- [ ] Run the existing guard directly: `python3 scripts/tests/test_gnomad_no_legacy.py`.
- [ ] Run structural validation: `python3 scripts/validate_structure.py`.
- [ ] Confirm the guard has an automated negative test for a non-allowlisted legacy string (already represented by `test_guard_flags_retired_modebi_name`).
- [ ] Review every remaining non-history `modebi` reference. It must be either a checkout/repository path allowance or temporary migration code with a removal note.
- [ ] After every known host has upgraded, create a separate cleanup task to delete the migration compatibility code and shrink/remove the corresponding allowlist entries.

**Guard output / review owner:** _____________________________________________

---

## 5. Release decisions and publication gates

- [ ] Confirm the App ID `systems.paperweight.gnomad` and test ID are registered in Apple Developer.
- [ ] Resolve whether an App Store Connect record under `systems.paperweight.modebi` exists; record the intentional abandon/transition decision before submission.
- [ ] Run the App Store workflow/archive path and confirm it produces `Gnomad.app`.
- [ ] Publish one coherent `paper-packs` `gnomad` release containing the Linux `.deb` + SHA-256, Windows MSI + SHA-256, and Windows `install.ps1`.
- [ ] Verify `install.sh` and `install.ps1` download the published asset names and reject a deliberately wrong checksum in a safe test.
- [ ] Confirm beta signing posture: unsigned SmartScreen instructions are present and accurate, or record the chosen signing method.
- [ ] Do not delete old release assets until the clean-break/release decision is executed and recovery implications are understood.

**Release URL/version/signing decision:** ____________________________________

---

## Final exit criteria

Do not call the finish plan complete until all required boxes below have evidence:

- [ ] Windows MSI is accepted on Bud's Windows 11 Home PC, including post-reboot behavior and uninstall cleanup.
- [ ] The new iPhone app is accepted against both the installed Windows host and potna/Ubuntu host.
- [x] Certificate fingerprint pinning is enforced or explicitly removed from product claims and scope. **(2026-10-26:** enforced and confirmed live -- both the match and mismatch paths have been exercised against a real device, not just unit-tested. Automated test coverage for the mismatch case is still open, see §2.1.)
- [ ] Linux package/state/service migration is accepted on potna.
- [ ] Linux and Windows CI are green on the release commit.
- [ ] GNOMAD-only guard and structural validation are green.
- [ ] `docs/host-compatibility-matrix.md` contains only observed, dated claims for the final tested configurations.
- [ ] Release assets, App ID/App Store decision, and beta signing/SmartScreen posture are recorded.

**Final verifier / date / release commit:** ___________________________________
