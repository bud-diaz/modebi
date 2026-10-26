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

Both the Windows host (fresh MSI) and the iOS app have just been rebuilt from the same
HEAD and reinstalled. The source-level fixes/features below are implemented and unit-
or CI-tested, but none have been exercised live from the device yet. In rough priority
order:

- [ ] **Terminal, live retest (highest priority -- never verified live against the real emulator).** Open Terminal against the Windows host and run a few commands: a plain one (`whoami`), one with columnar/colored output (`Get-ChildItem` or `dir /w`), and ideally something that moves the cursor around (even just arrow-keying through PowerShell's own line history). Confirm: no literal escape-sequence garbage, no crash, text lands in the right place. Known, accepted limitation to expect: individual keystrokes (arrows, Ctrl+C) aren't sent live yet, so don't expect to interactively drive something like `htop`.
- [ ] **Not-Desk shows "Coming Soon" correctly.** On the Setup screen with the Windows host paired, confirm the row reads "Not-Desk · Primary Mirror (Coming Soon)" with the new subtitle, and that the toggle is disabled (not just mislabeled).
- [ ] **Ordinary Desktop (mirrored RDP) is unaffected.** Connect via the normal Desktop tab (not Not-Desk) and confirm first frame, typing, click/right-click, rotation, and backgrounding still all work -- this path shouldn't have been touched by any of this round's changes, but it's worth confirming nothing regressed.
- [ ] **Certificate-pin enforcement doesn't break the normal connect path.** The existing pairing should still authenticate (its token lives under the user's home directory on rwmedia, not `Program Files`, so the uninstall/reinstall shouldn't have invalidated it) -- confirm a Desktop/Not-Desk-gated connection attempt still succeeds normally. True mismatch-rejection is hard to test without deliberately standing up a second/replaced certificate; treat that as a separate, lower-priority exercise if you want to pursue it.
- [ ] **Home-grid app launch (never done in any prior round).** Launch Notepad and Calculator from the Home grid; confirm each becomes visible in the Desktop tab.
- [ ] **Files still read-only.** Browse `Documents` again as a quick regression check.

**Evidence / exceptions:** ___________________________________________________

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
- [ ] Confirm the capability values are observed, not assumed:
  - [x] `platform: windows` (observed from `/v1/health`)
  - [x] `desktopServer: supported` (observed from `/v1/health`)
  - [ ] `appLaunch: supported`
  - [ ] `terminal: supported`
  - [ ] `files: read_only`
  - [ ] phone/display-mode capability remains unsupported on Windows
- [~] The companion now listens on `0.0.0.0:8765` so the paired phone can reach it; `/v1/health` was verified from potna over Tailscale at `100.117.28.55`. The installed firewall rule remains Private/LocalSubnet and no public-internet exposure was configured. Reconfirm the final intended LAN/Tailnet scope before release.

**Observed health payload / date (2026-10-24):** `{"status":"ok","service":"gnomadd","version":"0.1.0","authRequired":true,"platform":"windows","desktopServer":"supported"}`. Authenticated `/v1/capabilities` values beyond these fields still need recording.

### 1.3 iPhone → installed Windows host product journey

Use the new GNOMAD iOS app and pair against the **installed MSI**, not the old spike or a debug server.

- [x] Paired with a generated code and reached the Windows desktop without entering the Windows-account password. This is the first live confirmation of the generated GNOMAD RDP credential path; inspect the saved profile fields separately before claiming certificate-pin enforcement.
- [x] Confirmed the Desktop tab connects and renders the current Windows desktop from the installed MSI host.
- [x] Verified first frame, typing (including modifiers), click, right-click, wheel/scroll, rotation, and background → foreground behavior. Qualitative result: all passed in the first Windows 11 Home/iPhone smoke test; latency and CPU were not measured.
- [ ] Launch Notepad from the Home grid; confirm it becomes visible in the Desktop tab.
- [ ] Launch Calculator from the Home grid; confirm it becomes visible in the Desktop tab.
- [~] Terminal did **not** reach a usable prompt on the tested build. It displayed the PowerShell cursor-position query as `[6n`, so `whoami` could not be run. Diagnosis: the plain-text client did not answer the ANSI `ESC[6n` terminal query. **(2026-10-25: superseded by a full minimal VT/ANSI emulator,** not just an `ESC[6n` reply -- see the Current Baseline entry above. 17 new unit tests plus all 161 `GnomadCore` tests pass, and the rebuilt app is installed on Bud's iPhone, but a live retest against a real Windows PowerShell/pwsh session is still outstanding.)
- [x] In Files, browsed `Documents`; normal navigation worked and write actions remained unavailable.
- [ ] Lock the PC and trigger a UAC consent prompt separately; record the actual secure-desktop result. Expected limitation: normal-user capture/input is unavailable. Do not claim support if it is frozen, black, or non-interactive.
- [x] No touch limitation was observed in this smoke test; touch checked out separately from the other input paths.

**Device/app evidence (2026-10-24):** Bud completed the first live iPhone → Windows 11 Home desktop session over Tailscale. Input, rotation, backgrounding, touch, and Files all checked out. Terminal is the known failing path on the tested build; Home-grid launch, secure desktop, reboot, and uninstall/reinstall remain untested.

### 1.4 Persistence, uninstall, and reinstall

- [ ] Reboot the Windows PC, log in, and confirm the `GNOMAD` task restarts `gnomadd`.
- [ ] Re-pair or confirm the intended pairing persistence behavior after reboot.
- [x] Uninstall the MSI in a controlled test window. **(2026-10-26:** done via `Uninstall-Package -Name "GNOMAD Host" -Force`, to replace a stale same-version install with a freshly CI-built MSI containing the PATH/bind-default fixes.)
- [~] Confirm uninstall removes the `GNOMAD` task, `GNOMAD` firewall rule/component, and installed binaries. **(2026-10-26:** confirmed the `GNOMAD` task and `C:\Program Files\GNOMAD` were both gone immediately after uninstall. Firewall rule state specifically was not independently checked during the gap -- only reconfirmed present after the subsequent reinstall.)
- [ ] Confirm no unintended firewall rule or scheduled task survives uninstall.
- [~] Reinstall and repeat a minimal pairing/desktop smoke test. **(2026-10-26:** reinstall confirmed clean (`msiexec` exit `0`); task, firewall rule, PATH, and companion health all reverified -- see the baseline bullet above. A pairing/Desktop smoke test from the iPhone itself is the next concrete action, not yet done this round; `gnomadd`'s pairing token persists under the user's home directory, not `Program Files`, so the existing pairing should survive this reinstall without needing a fresh pairing code.)

**Evidence / exceptions:** 2026-10-26 reinstall cycle documented above and in the baseline bullet; reboot-persistence and firewall-rule-during-uninstall-gap remain unchecked.

---

## 2. Phase D — iPhone Windows-support completion

### 2.1 Finish the missing behavior before claiming it

- [ ] Route remaining hard-coded Ubuntu-specific UI copy through one platform-aware helper; review `HostSetupView`, `PairHostView`, `SetupScreen`, `MachinesScreen`, and `TerminalView` at minimum.
- [ ] Add a truthful secure-desktop state only after the host API can actually report it. Otherwise retain the documented limitation; do not synthesize a status.
- [~] Implement and test **certificate-pin enforcement** in the linked FreeRDP path. Persisting the fingerprint alone is not acceptance. **(2026-10-25: implemented.)** `CompanionCertificatePinStore`'s persisted fingerprint now gates `-session:verifyCertificateWithParams:` in both bridge copies (native Xcode + xtool/Linux): a match auto-accepts, a mismatch auto-refuses, no stored pin falls through to the existing TOFU prompt unchanged. Two new `RDPClientContractTests` cover the Swift-side `pinnedFingerprintLookup` resolution; the ObjC++ comparison itself has no unit-test harness in this repo and has not been exercised against a live mismatched/replaced certificate -- still needs a device test with a deliberately swapped host cert to close this out.
- [ ] Add/confirm tests for: legacy host without `platform`, host without `desktopServer`, Windows pair auto-fill, generated credential storage, and a mismatched/replaced certificate fingerprint.

### 2.2 Physical app acceptance

- [ ] Build the renamed bundle and install it with `xtool` on Bud's iPhone as a separate `systems.paperweight.gnomad` app.
- [ ] Complete the Windows journey in §1.3 on that build.
- [ ] Re-add and test a potna/Ubuntu host on the same new app: Desktop, Home grid/app launch, Terminal, Files, and theme persistence across relaunch.
- [ ] Confirm Phone Display controls are hidden when the capability is unsupported (Windows) and shown only when supported (Linux).
- [ ] After all comparison/recovery needs are complete, delete the old modebi app from the phone.

**Build/device evidence:** ___________________________________________________

---

## 3. Phase B/C migration acceptance on potna

Run this in a planned maintenance window; it changes host-side state and the `modebi-phone` account.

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
- [ ] Certificate fingerprint pinning is enforced or explicitly removed from product claims and scope.
- [ ] Linux package/state/service migration is accepted on potna.
- [ ] Linux and Windows CI are green on the release commit.
- [ ] GNOMAD-only guard and structural validation are green.
- [ ] `docs/host-compatibility-matrix.md` contains only observed, dated claims for the final tested configurations.
- [ ] Release assets, App ID/App Store decision, and beta signing/SmartScreen posture are recorded.

**Final verifier / date / release commit:** ___________________________________
