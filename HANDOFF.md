# Modebi Handoff

### 2026-11-20 — Not-Desk UI scale made user-configurable (preset + fine-tune slider), shipped to `main`

Addresses Bud's ask to make Not-Desk "feel like a native app, nearly emulating Ubuntu touch" instead of a shrunk desktop. Not-Desk previously sent a hardcoded 300% RDP DPI hint (`FreeRDP_DesktopScaleFactor`/`DeviceScaleFactor` in `ios_freerdp.mm`'s `ios_pre_connect`) with no user control. Shipped in two passes, both on `main` (`648e753`, "feat(ios): add user-configurable Not-Desk UI scale with fine-tune slider"):

1. A "Not-Desk scale" segmented picker in Settings -> Viewer (`SetupScreen.swift`) backed by a new `NotDeskScale` enum (Compact 150% / Balanced 225% / Touch 300%, default Touch so existing sessions look unchanged), threaded through `HostProfile` -> `GnomadAppState` -> `FreeRDPAdapter` -> the native bridge (`GnomadFreeRDPLauncher`/`RDPSessionViewController`) down to `ios_freerdp.mm`, replacing the old literal `300` in both `ios_pre_connect` and `ios_send_monitor_layout`.
2. A fine-tune slider beneath the picker, ranging from each preset's own base value to +100 in 20-point steps (e.g. Compact 150-250%, Touch 300-400%) -- purely a Swift-layer addition (`NotDeskScale.fineTuneRange`, `HostProfile.notDeskScaleFineTunePercent`, `GnomadAppState.notDeskEffectiveScalePercent`/`setNotDeskScaleFineTune`), since the native bridge already took an arbitrary raw percent rather than the enum.

Client-only by design decision -- does not touch the separate, already-parked host-side Mutter logical-monitor scale in `host/gnomadd/src/geometry.rs` (gated behind `GNOMAD_PHONE_GEOMETRY=apply`, off by default; a past attempt to mutate it live crashed GNOME Shell, see the 2026-10-19 entry below).

**Verified:** full `swift test` in `GnomadCore` (189/189, including new `NotDeskScaleTests`), `scripts/validate_structure.py`, the `scripts/tests/test_track_c_bridge.py` structural suite (updated the test that had asserted the old literal 300%), `GnomadUI` cross-build typecheck against the real iOS SDK, and -- for the first pass only, since the second touched no native/bridge files -- a full `assemble-gnomad-app.sh` native build (Objective-C++ bridge compiled and linked clean). **Not yet verified on a physical device**: how Compact/Balanced/Touch and the fine-tune slider actually feel in a live Not-Desk session. That on-device comparison, and any decision to change the shipped default away from Touch/300%, is still open.

### 2026-11-13 — Apple Guideline 2.1 rejection on GNOMAD iOS submission (version 1.0, build 3) -- demo video required, resubmission prepped but not yet sent

Apple's Resolution Center sent a Guideline 2.1 ("Information Needed") message on the live `systems.paperweight.gnomad` submission, version **1.0, build 3** (the build with the ITMS-91061 privacy-manifest fix -- see the 2026-10-31 entry below), reviewed 2026-11-13 on an iPad Air 11-inch. Apple wants a demo video recorded on a physical iOS device showing the current version in use, documenting all app features, services, and user permission requests, linked in App Review Information -> Notes, plus a direct reply to the message.

**Notable: build 3 passed binary validation this time** -- no repeat of the ITMS-91061 privacy-manifest rejection -- and reached human review. This 2.1 request is purely about the demo video/notes, not the binary, so **no new build or code change is needed** to resolve it.

**Also notable: this isn't the first attempt at the demo-video mitigation.** `docs/app-store-listing.md`'s "App Review notes" section had already drafted this exact mitigation (video + notes, because a fresh install can't be exercised without a real host) before the first submission went out, and per Bud a video was in fact recorded and linked in Notes before this submission -- Apple rejected anyway, for a reason not spelled out beyond its standard boilerplate. Candidate causes identified for the retake: the recording not clearly reading as a physical device (vs. simulator/ambiguous capture), the Face ID system prompt not actually firing on camera (if Face ID was already enabled from a prior run), a broken/sign-in-gated video link, or a version mismatch between the video and build 3.

**Prepped, not yet executed:**
- Full recording plan/shot list: `/home/bud/.claude/plans/giggly-prancing-seahorse.md` -- confirmed via `apps/ios/Gnomad/Info.plist` that Face ID (`NSFaceIDUsageDescription`, an optional app-lock) is the app's only permission prompt; script covers onboarding, the Face ID prompt, pairing to potna (Ubuntu), Desktop, Home-grid app launch, Terminal, Files, Setup/capabilities, and Activity.
- Copy-paste-ready Notes field text and Resolution Center reply text: `docs/2026-11-13-appstore-21-resubmission-notes.md` (placeholders only for the video link and reviewer contact).

**Exact recording source identified via GitHub Actions, and `production` fixed to match it:** the last successful "Release to App Store" workflow run (`41177192719`, 2026-10-31T06:34:45Z) built from `cb4fc61` ("fix(ios): embed privacy manifest in crypto.framework, bump build to 3") -- that commit is what Apple actually has as build 3. It was only ever on `main`; the `production` branch was stale at the *rejected* build 2 (no privacy-manifest fix, `CURRENT_PROJECT_VERSION: "1"`) the whole time, its last update (`7844302`, 2026-10-30) being a no-op merge with zero unique content. `production` has now been force-updated to `cb4fc61` (confirmed content-safe first: `git diff` between `production`'s old tip and its merge-base with `main` was empty). The demo video must be recorded against this exact state, not current `main` -- `main` has since added Not-Desk rotate, the Terminal/UI redesign, and other features build 3 doesn't contain.

**On-device build staged for the retake, ready to install:** set up a git worktree at `/home/bud/modebi-appstore-build3` (detached HEAD at `cb4fc61`), built `apps/ios/GnomadLinuxApp` (bundle ID `systems.paperweight.gnomad` -- same slot as the real App Store build) via the existing Linux-cross path (`scripts/linux-cross/assemble-gnomad-app.sh`), reusing the already-built FreeRDP deps and ibtool-compiled `.nib`s at `~/freerdp-ios-spike-linux/FreeRDP`. Build succeeded clean (only pre-existing warnings, no errors). No iPhone was connected this session (`xtool devices` found nothing), so the final step wasn't run -- once the phone is connected:
```
xtool install /home/bud/modebi-appstore-build3/apps/ios/GnomadLinuxApp/xtool/GnomadLinuxApp.app
```

**Decision (2026-11-14): dropping this instead of resubmitting.** Bud decided not to chase a second demo-video attempt for build 3 -- since the next version (with the accumulated feature work below) will need its own fresh demo video anyway once it ships, there's no point recording one twice. Build 3's submission will be abandoned/withdrawn in App Store Connect rather than resubmitted. The recording plan, Notes/reply drafts, and the staged `cb4fc61` on-device build above are kept for reference (the Face ID/permission findings and shot list still apply to whatever video eventually accompanies the next real submission), but are no longer being acted on.

**Next step:** scope and build the features Bud wants to add before cutting the next version, then release via the documented process below once ready (also fix the `project.yml`/`Base.xcconfig` version-number mismatch as part of that release, since `project.yml`'s `settings.base` is what actually wins for the real App Store target).

### 2026-11-14 — Release pipeline for the next App Store version, documented

Traced the real release path end-to-end from `.github/workflows/release-app-store.yml` (manual `workflow_dispatch` only, `macos-26` runner): `xcodegen generate` from `apps/ios/project.yml` -> fetch a prebuilt vendored FreeRDP tree from the `freerdp-ios-frameworks-v1` GitHub Release asset -> `xcodebuild archive` + `-exportArchive` -> verify `Assets.car`/`CFBundleIconName` actually embedded -> `altool --upload-app` using the `ASC_API_KEY_ID`/`ASC_API_ISSUER_ID`/`ASC_API_KEY_P8_BASE64` repo secrets. Confirmed this is what actually produced build 3 (`cb4fc61`, via Actions run `41177192719`).

**Found a live bug blocking a clean next release:** `apps/ios/project.yml`'s `settings.base` (`MARKETING_VERSION: "0.1.0"`, `CURRENT_PROJECT_VERSION: "3"`) writes directly into the Xcode target's build settings, which **wins over** `Config/Base.xcconfig`'s values (`1.1.0`/`4`) even though `Release.xcconfig` `#include`s it -- explicit `buildSettings` in the `.pbxproj` beat a base-configuration xcconfig for the same key. This is why `812bec6`'s intended bump to `1.1.0 (4)` never actually took effect for the real App Store target; build 3 shipped as `0.1.0 (3)` from `project.yml` regardless. **Needs `project.yml` itself bumped** (and `Base.xcconfig` reconciled to match) before the next release, not just `Base.xcconfig`.

To cut the next version: bump `project.yml`'s version fields, land the desired feature work on `main`, run the `Release to App Store` workflow, then in App Store Connect attach the processed build to a new version, write release notes, and (per the 2.1 history above) record a fresh demo video for whatever's new before submitting. Afterward, fast-forward `production` again to the actually-archived commit, same as was just done for `cb4fc61`.

### 2026-11-08 — GNOMAD Desktop built, deployed, and paired with Potna on rwmedia

**Windows target:** `rwmedia` (SSH user `bud`, Tailscale `100.117.28.55`). Its working tree fast-forwarded through `8d5f1b5`. The first two copied executables were **not real Tauri production builds**: direct `cargo build --release` emits Tauri's dev-mode config, which loads the Vite `localhost:5173` URL and produces `ERR_CONNECTION_REFUSED`. The actual root cause blocking `tauri build` was also fixed in `8d5f1b5`: CLI hooks run with `apps/desktop` as their working directory, so `--prefix ../ui` resolved incorrectly to `apps/ui`; the hooks now use `--prefix ui`. Verified on rwmedia with the installed Node Tauri CLI: `tauri build --no-bundle` ran its UI production build (`tsc` + Vite) then built the native executable successfully. The real deployed production binary is `C:\Users\13125\GNOMAD\Desktop\GNOMAD-Desktop-production.exe` (21.7 MB; SHA-256 `afe71d72dfe8f35ff33f7195a6a97114d36471569758476394389f49f40bd3a7`) and `Launch-GNOMAD-Desktop.cmd` now starts that file.

**Fixed three build blockers discovered only by the clean Windows path:** (1) desktop is a standalone Cargo workspace, so it did not inherit `host/Cargo.toml`'s `[patch.crates-io]` for GNOMAD's vendored `ironrdp-server`; added the same patch to `apps/desktop/src-tauri/Cargo.toml` and updated its lockfile (`79150fa`). (2) The real `app` feature invoked `tauri_build::build()` while failing to enable optional `tauri-build`; `app` now enables both `tauri` and `tauri-build` (`1f5ca72`). (3) Tauri's Windows resource build requires `icons/icon.ico`, while only a PNG existed; generated and tracked a multi-size ICO from the current 1024px app icon (`b352c5f`). Local core test suite is green (20 tests) and the Windows `cargo test --no-default-features` suite is green (20 tests; two pre-existing unused-import warnings under Windows). The Windows `cargo build --release` is green.

**Potna connectivity:** from rwmedia, `curl http://100.114.196.114:8765/v1/health` returns `status=ok`, `service=gnomadd`, `authRequired=true`, `platform=linux`. Potna's actual user service is `systemctl --user gnomad.service` (not a system-wide `gnomadd.service`) and exposes its control socket at `/run/user/1000/gnomad/gnomadd.sock`. `desktopServer=unsupported` is expected for this Linux host; Desktop's pairing, apps, files, and terminal flows remain available, but the embedded Desktop/RDP-server feature will not be offered by this host.

**Live result:** Bud confirmed the Windows UI saved and selected the Potna profile, then paired successfully using a fresh `gnomad pair` code. The UI reported **“Paired. Desktop server: no”** — expected because Potna is a Linux companion with `desktopServer=unsupported`. Pairing tokens and RDP credentials remain stored in the OS keychain rather than project files. The remaining useful smoke test is an authenticated Apps, Files, or Terminal action from rwmedia.

### 2026-11-02 — Open-source readiness audit delivered; Rust license table regenerated (124 → 374 crates, full texts)

Read-only audit doc `docs/GNOMAD-Open-Source.md` (plus its companion `docs/2026-11-02-open-source-audit.md`), asked for separately from any code work: covers the iOS/companion coupling, dependency and secrets findings, a recommended starting model for going open-source, risks, and the founder decisions still open (open-source or stay closed; license choice -- Apache-2.0 would match FreeRDP's own license if opened). No decision was made this session; this is scoping only, same posture as the 2026-10-26 secure-desktop scoping entry below.

Also closed the decision-independent parts of `THIRD-PARTY-NOTICES.md`'s existing TODOs (tracked in `docs/TODO-owner-actions.md`): regenerated the Rust crate/license table via `cargo about` (new `scripts/gen_rust_third_party_licenses.py`, new `host/about.toml` config) into `THIRD-PARTY-LICENSES-RUST.md` -- 374 crates with full license/copyright texts, replacing a stale 124-crate table that had neither. Confirmed the pinned FreeRDP build's actually-linked libraries from its CMake configure flags: OpenSSL 4.0.1, with cJSON/Opus/libpng/libwebp/libjpeg/uriparser/FFmpeg/OpenH264 all explicitly `WITH_*=OFF` -- closes that open item without needing a live FreeRDP checkout. zlib (vendored vs. system) remains unconfirmed -- needs the Mac FreeRDP checkout's CMake cache/log, not resolvable from this repo alone; still open in `docs/TODO-owner-actions.md`.

### 2026-10-31 — Apple's ITMS-91061 rejection fixed (missing privacy manifest in embedded crypto.framework), build bumped to 3 -- NOT YET rebuilt/resubmitted

Apple rejected the actual App Store submission (Build 2) with ITMS-91061: the embedded FreeRDP `crypto.framework` (OpenSSL) ships without a `PrivacyInfo.xcprivacy`, matching Apple's BoringSSL/`openssl_grpc` third-party-SDK signature that now requires one. Fixed source-only, three files: a new `apps/ios/Gnomad/ThirdPartyPrivacyManifests/crypto.xcprivacy` (empty/no-collection manifest -- OpenSSL collects nothing, tracks nothing); a new `postbuildScripts` entry in `apps/ios/project.yml` that copies it into `crypto.framework/PrivacyInfo.xcprivacy` after every build (`basedOnDependencyAnalysis: false`, so it isn't skipped by Xcode's incremental-build heuristics) -- this way the manifest survives any future FreeRDP framework rebuild instead of needing to be hand-copied in again; and `CURRENT_PROJECT_VERSION` bumped `1` → `3` in both `apps/ios/Config/Base.xcconfig` and `project.yml` (past the already-submitted-and-rejected Build 2, which despite the rejection still consumed that build number in App Store Connect).

**Not yet done, and this is the actual blocker on everything else in this file:** this fix has never been built. It landed from a session with no Mac/Xcode access (same constraint noted throughout this file for native-bridge changes) -- there's no way to compile the real Xcode target or confirm the postbuild script actually fires and produces a signable `.ipa` from this box. Needs: a Mac build via the official `apps/ios/project.yml`/`xcodegen`/`xcodebuild` path (not the Linux-cross `xtool` path, which doesn't carry `postbuildScripts` or produce an App-Store-signed archive), confirmation the manifest lands inside the shipped `crypto.framework`, then upload Build 3 to App Store Connect and resubmit.

### 2026-11-07 — IMPLEMENTED AND LIVE-VERIFIED: Not-Desk "Extend vs Rotate · this monitor" choice

**Branch / commit:** `claude/gnomad-not-desk-orientation-fhgz2y`, `bd86b53` ("feat: let Not-Desk rotate the primary monitor instead of extending"). No PR opened yet.

**How this came up:** Bud asked why Not-Desk extends (GNOME Remote Desktop `extend`, a separate virtual display) instead of rotating the primary display, noting that display settings *can* be changed and applied mid-RDP-session. Answer: it is not a technical limit. It was a deliberate safety choice after the 2026-10-19 hand-built Mutter `ApplyMonitorsConfig` call crashed GNOME Shell (signal 11) and dropped Bud's session to GDM (see the 2026-10-19 "Parked" entry below and `docs/phone-display-geometry-investigation.md`). A rotated physical monitor also doesn't undo itself if the phone drops or gnomadd crashes, whereas the extended display disappears by itself on disconnect. GNOME Settings works mid-session because it builds a complete, validated layout and has its own "Keep changes?" auto-revert. Bud then asked for the method to be a user choice when enabling Not-Desk.

**What was built:**

- **Host** -- `host/gnomadd/src/rotate.rs` (`RotateService`, `RotateBackend`, `GdctlRotateBackend`; Windows stub `rotate_windows.rs` always reports unsupported):
  - `/v1/display/mode` accepts `{"mode":"rotate"}` (existing `phone`/`mirror` unchanged). `GET` reports `mode: "rotate"` while GNOMAD owns a rotation. `/v1/capabilities` adds `displayRotate: supported|unsupported`.
  - Rotate keeps GRD in `mirror-primary` (it switches a GNOMAD-owned `extend` back first) and changes **only** the primary monitor's transform to 90°. Every other field is restated from a fresh probe read. It reuses `geometry.rs`'s `gdctl_args`/`transform_name` (now `pub(crate)`).
  - Order of operations: probe, then `gdctl set --verify`, then durably write `$XDG_STATE_HOME/gnomad/rotate-restore.json` (full pre-rotation layout, private perms, fsync), then `gdctl set`. It never uses `--persistent` and never retries. If the apply is rejected, the record is deleted (nothing to undo).
  - **Refuses with no `gdctl` call** for: multi-monitor layouts (rotating one changes its logical size and would overlap neighbours; recomputing positions is exactly the hand-built guessing that crashed Mutter), an already-rotated primary, no or multiple primaries, a connected RDP client, or a failed probe.
  - **Restore paths:** a `mirror` or `phone` request; gnomadd start-up (`AppState::new_rotate`, alongside the existing display recovery); and a watchdog (5 s poll) that restores once no RDP client has been connected for 60 s, counted from the rotation or from the last time a client was seen. Restore is skipped, and the record dropped, if the primary's transform is no longer the one GNOMAD applied (the user changed it) or the connector vanished.
  - Every step is appended to `geometry-apply.log` (readable after a GDM ejection, same as `geometry.rs`).
  - `GNOMAD_PRIMARY_ROTATE`: unset/`apply` = on; `verify-only` = dry-run only (`503 rotate_verify_only`); anything else = off (capability unsupported). Documented in `host/packaging/debian/gnomad.env`.
  - New HTTP errors: `409 rotate_refused`, `409 display_extend_active`, `409 display_client_connected`, `503 rotate_unsupported`/`rotate_verify_only`, `500 rotate_failed`. All are in `shared/api/gnomad-openapi.yaml`.
- **iOS:**
  - `GnomadCore/Models/NotDeskMethod.swift` (`.extend` default, `.rotatePrimary`), saved per host as optional `HostProfile.notDeskMethod`, so old profiles decode as extend.
  - `DisplayMode.rotate`, and `CapabilitiesResponse.displayRotate` (defaults to `"unsupported"` for older hosts).
  - `CompanionCoordinator.prepareDisplay(for:mode:)` generalizes the old `phone: Bool` version, which is kept as a wrapper. `prepareNotDesk(..., method:)` returns the new `.linuxRotatedPrimary`. A failed rotate falls back to a native connection with "Couldn't rotate the monitor; connecting at primary size." and **never silently switches to extend**.
  - `GnomadAppState`: `notDeskRotateAvailable`, `notDeskMethod` (a saved rotate reads as extend whenever the host can't rotate), and `setNotDeskMethod`. Rotate requests no portrait frame size; GRD streams the rotated monitor at its own size.
  - `SetupScreen`: an "Extend · own display / Rotate · this monitor" segmented picker plus an explanation, shown only when the host supports rotate. The portrait-shape preset picker is hidden while Rotate is selected, and the Linux toggle subtitle follows the chosen method.
  - `ConnectingScreen` discloses "Your PC's monitor is rotated to portrait for this session."
- **Docs:** `docs/phone-display-geometry-investigation.md` has a 2026-11-07 update section with the safety design and the live-test gates.

**Verified offline (this session, Linux):** `cargo test --workspace` all green (13 new integration tests in `host/gnomadd/tests/rotate.rs` covering verify-then-apply, verify failure, apply rejection, verify-only, off, refusals, a user-changed rotation being kept, start-up recovery, the watchdog idle restore, a corrupt record, and the HTTP rotate/mirror/phone/409 flows; plus 3 unit tests in `rotate.rs`); `cargo fmt --check` clean; `cargo clippy -p gnomadd --all-targets` clean; `pytest scripts/tests` 44/44; `validate_structure.py` clean; OpenAPI parses.

**Verified live on potna (2026-11-07, this session, run directly on potna rather than a separate dev box):**
- `swift test` in `apps/ios/GnomadCore`: 182/182, including the 4 new `CompanionCoordinatorTests`.
- `cargo test --workspace` run natively on potna (not just cross-compiled): all green, including the 13 `rotate.rs` integration tests.
- `pytest scripts/tests` 44/44, `validate_structure.py` clean.
- Rebuilt the `.deb` via `scripts/ubuntu/setup-test-host.sh --stage-only` and installed with `sudo dpkg -i` -- note for next time: `sudo apt-get install -y ./gnomad-host_0.1.0_amd64.deb` **silently no-ops** when the version number hasn't changed (no error, nothing updates); only `dpkg -i` actually forces it. Caught this because the binary hash and `/etc/gnomad/gnomad.env` didn't change after the first "successful" `apt-get install`.
- **Gate 1 (verify-only):** first attempt refused with `primary HDMI-1 is already rotated (transform 1)` -- not a bug, Bud's desktop genuinely was already in portrait at that moment from earlier testing; he set it back to landscape and retried. Second attempt: real `gdctl set --verify` logged `rotate verify ok`, then correctly stopped short of applying (`error=VerifyOnly`), confirmed zero visible change.
- **Gate 2 (apply):** `gdctl show` confirmed `Transform: 90` for real, Bud confirmed the physical screen visibly rotated to portrait, `rotate-restore.json` held the correct pre-rotation record.
- **Open question closed:** the iOS session view adopted the rotated framebuffer correctly -- full portrait, right orientation, no stretching/cropping.
- **Restore-on-disconnect:** ending the session normally restored the display; `probe-display-topology.py` output diffed byte-identical to the pre-rotation baseline, and `rotate-restore.json` was cleaned up.
- **Idle-watchdog restore:** force-quitting the app with the primary still rotated produced a clean watchdog restore -- the log explicitly shows `no RDP client connected; restoring primary rotation`, firing ~90 s after rotation (matching the 60 s idle timeout plus the 5 s poll granularity). An earlier attempt took ~5.5 minutes end-to-end, but that was Bud's own delay in actually force-quitting, not a host-side timing issue.
- **Start-up recovery, isolated from the watchdog:** rotated the display with an active client, force-quit, then `systemctl --user restart gnomad.service` within seconds (deliberately before the watchdog's 60 s could fire). The restore fired in the same wall-clock second as the restart, in `AppState`'s own start-up `recover()` path, not the watchdog -- cleanly proving that code path independently.
- Final state after every gate: `gdctl show` reports `Transform: normal`, no `rotate-restore.json`, `probe-display-topology.py` identical to baseline. `GNOMAD_PRIMARY_ROTATE` was left set to `apply` in `/etc/gnomad/gnomad.env` (the intended default) after testing, so Rotate is live and usable going forward.

**Design choices worth revisiting if Bud wants:** rotation is fixed at 90° (Portrait Right was the 2026-10-19 ask; a 270° option would be a small enum addition), single-monitor only, and on by default once a host advertises it (the env var is the host-side kill switch).

### 2026-10-30 — iOS Terminal/Machines redesign + on-device bug fixes: BUILT, partially installed -- Bud is aiming for a screen-recording + App Store submission once this and the Not-Desk entry below are both verified clean

**Two commits, both offline-verified, only the first is actually on Bud's phone right now:**

1. `fdce2b3` "redesign Terminal/Machines UI" -- the main redesign, covering 7 areas: (a) Terminal now uses the shared `GnomadWindow(style: .terminal)` chrome + `GnomadPalette`/`GnomadTypography` instead of raw system UI, with a themed ANSI-color mapping; (b) "On \<Platform\> Desktop"'s collapsed state shows exactly 3 user-reorderable tiles (Terminal, Files, "+") via a new long-press-to-wiggle `OnDesktopQuickTileRow`, order persisted in `OnDesktopQuickTileOrderStore` (`GnomadCore`, global `UserDefaults`, not per-host); (c) a "+" tile opens `CustomShortcutsView` -- user-defined "launch GNOMAD Terminal, auto-run this command" shortcuts (`CustomTerminalShortcutStore`, client-only, zero host/Rust changes, matches the macOS `.command`-file spirit Bud asked for); (d) the two "open a terminal" paths (GNOMAD's own WebSocket PTY vs. the desktop's own terminal emulator app) are consolidated behind one Terminal tile: tap asks which via `.confirmationDialog` (detecting "the desktop terminal" generically through the XDG `TerminalEmulator` category on discovered `HostApp`s, never a hard-coded app id), long-press on the *expanded* grid's tile skips straight to GNOMAD Terminal; (e) tapping a `GnomadWindow` title label now toggles it open/closed too, not just the minimize/maximize buttons (`onTitleTap`, opt-in per window so Activity/Settings are unaffected); (f) the three tabs (Machines/Activity/Settings) are a real `TabView(.page(indexDisplayMode: .never))` now, so swiping switches tabs, with the existing `GnomadTabBar` kept as the visible selector; (g) "Your Machines"' vertical card list became a horizontal, snap-to-selected carousel (`ScrollView` + `.scrollTargetBehavior(.viewAligned)`), with card deletion moved from swipe-to-reveal (now claimed by carousel paging) to long-press + `.confirmationDialog`. Full plan this was built from: `/home/bud/.claude/plans/delightful-chasing-conway.md` (outside the repo, in the planning user's `~/.claude/plans/` -- may not exist in a future session's environment; the summary above and the diff itself are the durable record).
2. `c72b91f` "terminal scrollback, boot banner redesign, direct pair-by-code, long-press gestures" -- four fixes Bud caught testing (1) live on-device, within minutes of it being installed:
   - **Long-press was completely broken** for quick-tile reorder and direct-to-Terminal (area (b)/(d) above) -- `GnomadAppIcon` is itself a `Button`, and `.onLongPressGesture` (which uses a plain `.gesture()` internally) silently loses to a `Button`'s own built-in gesture recognizer and never fires. Fixed by switching both to `.simultaneousGesture(LongPressGesture(...))`. The card-delete long-press (area (g)) worked because it's attached to `MachineCard`, which isn't itself a `Button` -- worth remembering next time a long-press is added to anything `GnomadAppIcon`-shaped.
   - **Terminal scrollback was simply absent**: `TerminalScreenBuffer` discarded the top row outright on every scroll (confirmed by a screenshot of a truncated `ls` -- content wasn't off-screen, it was gone). `scrollUpOneLine()` now archives the discarded row into a capped (1000-line) `scrollback` array, cleared on `reset()`; `TerminalScreenView` draws it above the live grid as one continuous surface, and `TerminalView` auto-scrolls to the bottom on new output via `ScrollViewReader` while still letting you scroll up to review history.
   - Boot banner redesigned per a reference screenshot Bud shared: a programmatically-generated ASCII mountain triangle + bold "GNOMAD" wordmark, both colored with the existing `GnomadPalette.hoodGradient`, plus the real app version (`SetupScreen.appVersion`, not a hardcoded string) and the tagline between dividers.
   - New `PairNewHostView`: "Add another machine" now asks (same `.confirmationDialog` pattern) "Enter Host Details" (existing `HostSetupView`) vs. "Pair With a Code" -- the latter takes just a host address + pairing code and saves+pairs in one step, reusing `appState.saveProfile` + `CompanionCoordinator.pair`. Still asks for the host address up front (the pairing code itself carries no address -- confirmed via `CompanionCoordinator.pair`'s `profile.companionBaseURL` dependency), so this isn't a fully code-only flow, just a much lighter one than the full form.

**Verification run after each commit:** `swift build` against the real iOS SDK via xtool's Linux-cross recipe (`scripts/linux-cross/README.md`'s "Quick path") -- clean both times; `swift test --package-path apps/ios/GnomadCore` -- 174/174 after the first commit, 178/178 after the second (new tests: `OnDesktopQuickTileOrderStoreTests`, `CustomTerminalShortcutStoreTests`, `TerminalScreenBufferTests`); `python3 scripts/validate_structure.py` -- clean (one needle check in it had to be updated when `SwipeToDeleteRow` was deleted from `MachineListView.swift`).

**Install status, exact and current as of this entry -- read before assuming anything is "done":**
- Both `fdce2b3`'s and `c72b91f`'s builds **are installed** on Bud's phone ("CJ's iPhone (2)", both confirmed via `xtool install` success) -- the device now has all four on-device fixes (long-press, scrollback, banner, direct pair-by-code). **Not yet confirmed working by Bud on-device** -- installed is not the same as verified; see the open items below before calling this done.

**Not yet confirmed on-device, flagged by the original plan and still open:** the swipe-gesture-nesting interaction between the new `TabView(.page)` tab-switching and the Machines carousel living inside it (does a swipe starting on a card correctly stay with the carousel, and one starting elsewhere correctly page tabs); the sequential sheet dismiss→present when tapping a custom shortcut (shortcuts sheet closes, Terminal sheet opens with `autoRunCommand` set -- watch the console for an "already presenting" SwiftUI warning).

**Bud's stated plan:** once this entry's fixes are confirmed installed and working, and the Not-Desk entry directly below is also verified live (Ubuntu `.deb` rebuilt/reinstalled + logout-login on potna, on-device Super+Shift+Left/Right + automatic-placement checks) -- do a screen recording and move toward App Store submission. If either side turns up more issues, keep iterating rather than shipping with something known-broken.

### 2026-10-30 — IMPLEMENTED AND LIVE-VERIFIED (2026-11-07): Not-Desk window placement (Super+Shift+Left/Right buttons + automatic correction rewrite)

**Both parts of `docs/2026-10-30-notdesk-window-placement-plan.md` are now implemented and all offline verification passes** (`swift test` in `GnomadCore` — 164/164; `node --test scripts/tests/test_dock_placement.mjs` — 6/6; `pytest scripts/tests/test_track_c_bridge.py` — 14/14 native-mirror byte-match; `scripts/validate_structure.py` — clean). **Generalized beyond the plan's literal text, so this isn't specific to Bud's current host** -- see the plan doc's new "Addendum" section: the automatic-correction connector lookup scans `Meta-0..Meta-31` instead of hard-coding `Meta-0` (Mutter's virtual-monitor index drifts upward across Phone Display reconnects within one GNOME session), and the manual button shipped as *two* buttons, `Super+Shift+Left` and `Super+Shift+Right`, since which direction actually reaches the phone monitor depends on that host's own `monitors.xml` layout, not something safe to assume. What's still outstanding, because this dev box can't do it: the host-side logout/login + live Not-Desk reconnect test (dock/physical-dock/iOS-Home-grid launches all landing on the phone monitor, idempotency on reconnect, pre-existing windows untouched). See the plan doc's own "Verification" and "Scheduling and rollback" sections for the exact live steps and the kill-switch (`gnomad dock-placement disable`) if Part A misbehaves on camera.

**On-device rebuild+reinstall done (2026-11-07):** confirmed `apps/ios/Gnomad/RDP/Bridge/` and the Linux-cross mirror are byte-identical (`pytest scripts/tests/test_track_c_bridge.py` -- 14/14) before building, then `scripts/linux-cross/assemble-gnomad-app.sh` + `xtool install --udid 00008110-000974400A23A01E` against the connected "CJ's iPhone (2)" -- clean build, `Successfully installed!`. This puts the current working tree (including the Super+Shift+Left/Right utility-pad buttons) on Bud's phone under the same `systems.paperweight.gnomad` bundle ID as the real App Store build, same as every other on-device verification in this file.

**Host-side live test, partially done (2026-11-07), run directly on potna (this session's environment, not the usual separate Linux dev box):** `gnome-extensions info gnomad-dock-placement@gnomad` showed `Enabled: Yes` / `State: ACTIVE` post-relogin, no load errors in this boot's `journalctl --user -b 0`. Watched `journalctl --user -f` live while Bud connected Not-Desk from the phone: automatic correction **fired correctly twice** -- `[GNOMAD dock placement] moved google-chrome to phone monitor` and `...moved org.gnome.Nautilus to phone monitor`, both logged right after the respective app launched (exact launch origin -- phone dock vs. physical dock vs. iOS Home grid -- not individually confirmed per window this round). Both processes confirmed still alive afterward (`pgrep`), not crashed.

**New bug found, reproducible, not yet root-caused:** every time Not-Desk disconnected (`Removed virtual monitor Meta-0` in the journal, both times it happened this session), Mutter immediately logged a burst of repeated assertions -- `meta_monitor_manager_get_logical_monitor_from_number: assertion '(unsigned int) number < g_list_length (manager->logical_monitors)' failed`, `meta_workspace_get_work_area_for_monitor: assertion 'logical_monitor != NULL' failed`, and once `meta_display_get_monitor_in_fullscreen`. Shell process stayed alive both times (not a crash), and Chrome/Nautilus's own processes survived, but the repeating (not single-fire) nature of the assertions suggests something -- most likely one of the two windows this extension just moved via `window.move_to_monitor()` in `placement.js` -- is still holding a cached reference to the now-destroyed monitor index and some layout/workspace recalculation keeps re-querying it. Not yet confirmed whether the affected window visually breaks (wrong position, stuck, needs a manual nudge to recover) -- that visual check was interrupted by a `/remote-control` switch before Bud could confirm. **Needs reproduction + visual confirmation, then likely a fix in the extension** (e.g. disconnect any window-level monitor-tracking on monitor-removal, or re-run placement/layout on the window before the monitor disappears) before this can be called clean.

**Remaining checks, all confirmed live by Bud (2026-11-07), closing out this item:** the physical-dock and iOS-Home-grid launch paths both land on the phone monitor; idempotency holds (reconnecting does not re-move an already-placed/pre-existing window); both `Super+Shift+Left` and `Super+Shift+Right` move the focused window as expected. The disconnect-assertion-spam bug above is confirmed **cosmetic, not functional** -- Bud watched the screen through several disconnects and nothing visibly breaks (no stuck/misplaced/frozen windows); the repeated `meta_monitor_manager_get_logical_monitor_from_number`/`meta_workspace_get_work_area_for_monitor` assertions are log noise only. Not pursuing a fix for it given that -- revisit only if it starts producing a visible symptom.

**This closes both parts of `docs/2026-10-30-notdesk-window-placement-plan.md`'s "Verification" section.** Not-Desk window placement (manual + automatic) is live-verified working end to end.

**Full implementation plan is at `docs/2026-10-30-notdesk-window-placement-plan.md`.** Start there, not here — this entry is just orientation for why it exists and what to do first in a fresh session. The plan itself contains every file:line touch point, both research passes' findings, and a validation pass's corrections; it was written to be executed without redoing that exploration.

**How this came up:** Bud wanted to demo potna's Not-Desk feature tonight (connecting Not-Desk, launching apps that land on the phone's virtual monitor). Along the way:
- A separate, now-resolved issue: potna's Desktop connect failed with an NLA logon error traced to a stale saved RDP password (Bud had reset `grdctl rdp set-credentials` and forgotten) -- fixed by re-entering the matching password in the app's Machine Details screen. Not related to window placement at all, just happened in the same session.
- A separate, now-resolved regression: the Not-Desk virtual-monitor topology's saved GNOME scale had drifted to 375% (should be ~300%, matching the RDP client's hardcoded `DesktopScaleFactor = 300` in `ios_freerdp.mm`). Fixed directly in `~/.config/monitors.xml` on potna (backed up first) and a minimal `/etc/xdg/monitors.xml` system-wide default was prepared for any future new account's first Not-Desk connection (install command given to Bud, requires his sudo).
- The actual window-placement bug: tapping an app icon on the phone's dock (or launching from GNOMAD's own Home grid) doesn't reliably land the new window on the phone's monitor (`Meta-0`). Bud remembered "patching this before" -- that memory turned out to be about two *different*, already-resolved things (the `dash-to-dock multi-monitor` setting that made the phone's dock appear at all, and the `Super+Shift+Right` manual-move keyboard shortcut) -- the actual automatic *correction* extension (`gnomad-dock-placement@gnomad`) has **never been confirmed working live**, per both `HANDOFF.md`'s own prior entries and `docs/phone-display-window-placement-investigation.md` (a later investigation that tried to reproduce the original misplacement and couldn't, under controlled conditions).

**What Bud asked for, which the plan covers:** (1) a new on-screen utility-pad button that sends `Super+Shift+Right` as a reliable manual fallback (implemented as a `Super+Shift+Left`/`Super+Shift+Right` pair -- see the "Generalized" note above), and (2) actually fixing the automatic case -- broadened to "anything launched during a Not-Desk session should land on the phone screen," not just dock clicks. This is a deliberate, explicit override of `docs/phone-display-window-placement-investigation.md`'s own prior recommendation against a "global `window-created` mover" -- noted in the plan as intentional, not an oversight.

**Why nothing was implemented in the planning session:** the user put that session into plan mode before authorizing any code changes, reviewed the plan, and asked for it to be persisted as a doc + this HANDOFF entry instead of executed immediately. A later session (also 2026-10-30) then implemented it directly from the plan doc with no redone exploration.

**To pick this up next:** read `docs/2026-10-30-notdesk-window-placement-plan.md`'s "Verification" and "Scheduling and rollback" sections and run the live host-side (logout/login) and on-device checks described there before any demo recording -- do that well before the recording window, not during it, since there's no safe live Shell reload if something needs fixing.

### 2026-10-29 — OPEN BUG: secure-desktop toast never appears live, despite the condition genuinely triggering; root cause still unknown

**For whoever picks this up next (including a fresh model with no prior context on this feature): this is the open, unresolved problem. Everything below it in this file is background/history, already working/verified unless stated otherwise.**

**Symptom.** The secure-desktop status feature (implemented 2026-10-26, see the entry below this one for the full original design) was supposed to show a toast on the phone -- "Waiting for the host's secure desktop (UAC prompt or lock screen) to clear…" -- whenever Windows' secure desktop blocks capture. Live-tested twice against rwmedia by Bud, genuinely triggering the condition both times (elevated PowerShell prompt; the Desktop mirror froze and touch/mouse input stopped working on the remote session -- both the documented, expected, *correct* behavior for secure desktop, confirming the trigger was real). **No toast appeared either time.** Total silence, not a wrong message or a garbled one.

**One real bug already found and fixed (2026-10-29), but it did not resolve the symptom.** `GnomadAppState.startSecureDesktopPollIfNeeded()` gated the poll loop on `profile.hostPlatform == .windows` -- but `hostProfile.hostPlatform` is only ever set once, inside `CompanionCoordinator.pair()`'s Windows branch (`CompanionCoordinator.swift:187`), and never refreshed afterward. Every other platform check in this codebase (`phoneDisplayAvailable`, `phoneDisplayComingSoon`, and `CompanionCoordinator.swift:108` itself) correctly prefers the live `capabilities?.platform` first, falling back to the persisted field -- this one spot didn't, and rwmedia's profile has been through many pair/re-pair cycles across many sessions, so it's plausible `hostPlatform` was simply never set on whatever's currently persisted. Fixed to match the established fallback order (`host/gnomadd` wasn't touched by this fix, Swift-only, commit `cf15b43`). **Rebuilt, reinstalled, retested live -- still silent.** So either this wasn't the only bug, or it wasn't a bug in the path that actually matters here.

**Second thing just added (2026-10-29, commit `7793b26`): Windows-side logging, which did not exist until now.** The `windows_subsystem = "windows"` fix (2026-10-26, separate earlier feature) made `gnomadd.exe` a GUI-subsystem binary specifically so Task Scheduler's `Interactive` logon never pops a console window. Side effect nobody caught until just now: **this also means stdout goes nowhere at all on Windows** -- no console, no file, nothing. Both live tests above happened completely blind: there was no way to inspect what `gnomadd` was actually doing during either attempt. Fixed by writing to `%LOCALAPPDATA%\GNOMAD\gnomadd.log` on Windows (Linux unchanged, still stdout/journald) -- see `init_tracing()` in `host/gnomadd/src/main.rs`. Also bumped the secure-desktop capture-retry logging from `debug!` to edge-triggered `info!` lines ("secure desktop active; capture blocked" / "... cleared; capture resumed") so the next test doesn't need a `RUST_LOG` override either. Hot-swapped onto rwmedia and confirmed the log file is actually being written (startup lines present) -- **but this has not yet been exercised through a real secure-desktop trigger.** The next live test is the first one that will have any host-side visibility at all.

**Leading hypothesis, unconfirmed:** the original 2026-10-26 implementation's entire premise rests on one comment in `capture.rs` (pre-existing, not written by me, not attributed to any specific prior live test in this file's history) asserting `IDXGIOutputDuplication::DuplicateOutput` fails with `E_ACCESSDENIED` specifically while the secure desktop is up. I searched this file's full history for any earlier entry confirming that was ever actually observed live (grepped for `E_ACCESSDENIED`/"secure desktop" across every prior entry) -- found none. It may be accurate (it matches general Desktop Duplication API documentation), or it may not hold for this specific Windows build/driver, or -- more likely given the mirror genuinely froze rather than erroring visibly -- the *already-open* `IDXGIOutputDuplication` from before the secure-desktop switch might not fail at all when the switch happens mid-session; it might just have `AcquireNextFrame` time out forever (`DXGI_ERROR_WAIT_TIMEOUT`, handled by `run()`'s loop at `capture.rs` as a silent `continue`, never tearing down the `Duplicator` and so **never reaching the `Duplicator::new()` call where the `E_ACCESSDENIED` detection lives at all**). If that's what's happening, the entire detection mechanism added on 2026-10-26 is sound in principle but is sitting in a code path that secure desktop never actually exercises mid-session -- it would only ever fire if a *brand new* connection attempted to start *while* the secure desktop was already up, not when an *existing* live connection's desktop switches to secure mid-session (which is the actual tested scenario both times). This is a real, plausible, previously-unconsidered gap and the most likely root cause right now, but it is **unconfirmed** -- the new logging above is what will confirm or rule it out.

**Concrete next step for whoever picks this up:** have Bud reconnect to rwmedia's Desktop, trigger the secure desktop again (elevated PowerShell, or Win+L through the session), then read `%LOCALAPPDATA%\GNOMAD\gnomadd.log` (reachable via the existing SSH access to `rwmedia`, e.g. `ssh rwmedia "type %LOCALAPPDATA%\GNOMAD\gnomadd.log"`, or scp it off). Two outcomes:
- **"secure desktop active" appears in the log:** the host-side detection does fire. The bug is downstream -- client poll loop, `RDPClient.setSecureDesktopActive`, the native `GnomadFreeRDPLauncher`/`GnomadFreeRDPDiagnosticSessionViewController` bridge call, or the toast call itself (`-gnomadSetSecureDesktopActive:` in `apps/ios/GnomadLinuxApp/Sources/GnomadRDPBridge/GnomadFreeRDPDiagnosticSessionViewController.m`, mirrored in `apps/ios/Gnomad/RDP/Bridge/`). Worth adding a quick `NSLog` inside that native method temporarily to narrow it further, since nothing in that chain currently logs anywhere visible to a human on the client side either.
- **"secure desktop active" never appears:** confirms the leading hypothesis above -- the `AcquireNextFrame`/`DXGI_ERROR_WAIT_TIMEOUT` path needs its own detection added (likely: if `AcquireNextFrame` times out continuously for some threshold with no successful frame, treat that as a secure-desktop-shaped condition too, not just a `DuplicateOutput` failure at `Duplicator::new()` time) rather than patching the existing `E_ACCESSDENIED` path, which may be correct but simply irrelevant to the actual live-session scenario.

**Full list of files in the plumbing chain, for reference:**
- Host: `host/gnomadd/src/desktop_server/secure_desktop.rs` (the `SecureDesktopCell`), `capture.rs` (`Duplicator::new()`, `DuplicatorError`, the retry loop in `spawn()`), `mod.rs` (`DesktopServerService.secure_desktop`, threading through `DuplicationDisplay`/`SingleSessionGuard`), `lib.rs` (`CapabilitiesResponse.secure_desktop_active`, the `capabilities` handler).
- Client (Swift): `GnomadCore/Sources/GnomadCore/Bridge/GnomadBridgeModels.swift` (`CapabilitiesResponse` decode), `GnomadCore/Sources/GnomadCore/Services/CompanionCoordinator.swift` (`refreshCapabilitiesSilently`), `GnomadCore/Sources/GnomadCore/RDP/RDPClient.swift`/`FreeRDPAdapter.swift`/`FakeRDPClient.swift` (`setSecureDesktopActive` protocol method), `GnomadUI/Sources/GnomadUI/App/GnomadAppState.swift` (`secureDesktopPollTask`, `startSecureDesktopPollIfNeeded`, the 2-second poll loop), `GnomadLinuxApp/Sources/GnomadLinuxApp/GnomadApp.swift` (wires the closure to the native call).
- Native (ObjC++, mirrored byte-identical between `apps/ios/GnomadLinuxApp/Sources/GnomadRDPBridge/` and `apps/ios/Gnomad/RDP/Bridge/` -- keep both in sync, `scripts/tests/test_track_c_bridge.py` enforces it for the `.m`/`.mm` files, not the headers): `GnomadFreeRDPLauncher.h`/`.m` (`+setSecureDesktopActiveOnActiveSession:`), `GnomadFreeRDPDiagnosticSessionViewController.h`/`.m` (`-gnomadSetSecureDesktopActive:`, the actual `makeToast:` call).

**Access notes for whoever continues this:** `rwmedia` is reachable via `ssh rwmedia` (Windows host, OpenSSH server, cmd.exe shell -- not bash; run one command per `ssh` invocation, `;`/`&&` don't work the way they do locally). The `GNOMAD` scheduled task must be stopped (`schtasks /end /tn GNOMAD`) before overwriting `gnomadd.exe` -- the file lock sometimes isn't released instantly after `/end` returns, a `copy` failing with "process cannot access the file" right after stopping it is expected and just needs a short retry, occasionally after an explicit `taskkill /PID <pid> /F` if `schtasks /run` already relaunched the stale binary in the meantime. This dev box has no Xcode/macOS -- native bridge changes can only be verified via `scripts/linux-cross/assemble-gnomad-app.sh` + `xtool install` to Bud's connected iPhone, never compiled/run locally beyond that.

### 2026-10-26 — Secure-desktop status implemented end-to-end, closing the last of Phase D's three §2.1 items

Built the feature scoped earlier this same day: a truthful secure-desktop (UAC consent prompt, Win+L lock screen) status during a live Windows Desktop session, instead of leaving the phone staring at a frozen/black Desktop tab with no explanation.

**Host (Rust).** DXGI Desktop Duplication already failed with `E_ACCESSDENIED` specifically while the secure desktop owns the display -- a normal, documented condition (`capture.rs`'s own existing comment said as much), but the capture retry loop only ever logged it generically alongside every other possible capture failure. Added `host/gnomadd/src/desktop_server/secure_desktop.rs` (new file): `SecureDesktopCell`, a plain `AtomicBool`, no platform dependency of its own -- same precedent `mirror_geometry` already set for keeping shared capture-thread state testable on every host platform even though only Windows ever writes to it. `Duplicator::new()` in `capture.rs` now distinguishes the specific `E_ACCESSDENIED` case via a new local `DuplicatorError` enum rather than losing it in a generic `anyhow::Error`; the capture retry loop sets the cell accordingly (`true` while blocked, `false` the moment it clears, cleared again on disconnect and on listener-generation restart). Exposed as `secureDesktopActive: bool` on `/v1/capabilities` (not `/v1/health` -- this is a live, authenticated-poll fact, not a health/version check); the non-Windows stand-in `DesktopServerService` always reports `false`.

**Client (Swift).** `CapabilitiesResponse` decodes the new field, defaulting to `false` for hosts built before this landed. `GnomadAppState` gained a `secureDesktopPollTask` that polls `/v1/capabilities` every 2 seconds, started only when `connectionStateDidChange` reaches `.connected` *and* the active profile's `hostPlatform == .windows` (Linux can never report this, so Linux sessions never pay for a poll loop with nothing to find), stopped on every other state transition. The actual network call is a new `CompanionCoordinator.refreshCapabilitiesSilently(for:)` -- deliberately distinct from the existing `refreshApps`: it never surfaces a visible error, never clears pairing, and never overwrites already-known capabilities with `nil` on a transient failure, since the RDP session's own connection state is already the authoritative signal for anything actually wrong with the connection itself. `RDPClient` gained a new protocol method, `setSecureDesktopActive(_:)`, implemented on both `FreeRDPAdapter` (forwards to a new closure, mirroring every other session-control method's shape) and `FakeRDPClient` (records calls for tests). The poll loop edge-triggers it -- only calls across the bridge on an actual change, not every 2-second tick.

**Native (Objective-C++).** `GnomadFreeRDPLauncher` gained `+setSecureDesktopActiveOnActiveSession:`, declared with an explicit `NS_SWIFT_NAME(setSecureDesktopActive(onActiveSession:))` rather than relying on the Clang importer's heuristic naming -- this dev box has no Xcode/UIKit to compile-verify a guessed Swift name against, so pinning it explicitly was the only way to be confident without a live build. Dispatches to a new `-gnomadSetSecureDesktopActive:` on `GnomadFreeRDPDiagnosticSessionViewController`, which shows a non-blocking toast via the `Toast+UIView` category already used elsewhere in this exact file (`sessionDidChangeParams`'s screen-settings-changed notice) -- reusing a proven mechanism rather than building a new persistent banner view from scratch, which would have meant guessing at Auto Layout/constraint behavior I can't see rendered. Edge-triggered via a new `_gnomadSecureDesktopActive` ivar so a repeated call with the same value is a no-op: the message shown is "Waiting for the host's secure desktop... to clear" while active, "Secure desktop cleared -- resuming" once it isn't. Mirrored byte-identical into both `apps/ios/Gnomad/RDP/Bridge/` (native Xcode target) and `apps/ios/GnomadLinuxApp/Sources/GnomadRDPBridge/` (xtool/Linux-cross target, the one actually installed on Bud's phone all session) -- confirmed via direct `diff` before copying that nothing else had drifted between the two trees, then via `cmp` after.

**Verification.** `cargo test --workspace` and `cargo check --target x86_64-pc-windows-gnu -p gnomadd` both clean, including two new tests: a `SecureDesktopCell` set/get round-trip unit test, and a `/v1/capabilities` integration test asserting `secureDesktopActive: false` absent a live capture session. `swift test` 164/164 (161 before this entry): two new `CapabilitiesResponse` decoding tests (old host defaults to `false`, a host that sends `true` decodes it) and one new `FreeRDPAdapter` contract test proving `setSecureDesktopActive` only forwards while connected. `python3 -m pytest scripts/tests/test_track_c_bridge.py` 14/14, including the byte-identical mirror check. `python3 scripts/validate_structure.py` -> `VALIDATION_OK warnings=0`. Built the release Windows binary, hot-swapped it onto rwmedia (stopped the task, replaced the binary, restarted), confirmed `/v1/health` healthy afterward. Rebuilt the iOS app via `assemble-gnomad-app.sh` + `xtool install` and reinstalled on Bud's iPhone -- the build itself compiling clean is the first real confirmation the `NS_SWIFT_NAME` bridging guess above was correct, not just plausible.

**Not yet verified:** nothing here has been exercised against a real UAC prompt or lock screen yet -- the toast firing, its wording reading sensibly in context, and the poll loop actually catching a live transition all still need a genuine on-device trigger, which only Bud can do (lock rwmedia or trigger a UAC prompt while connected from the phone). This closes out all three items the finish plan's §2.1 listed under "Finish the missing behavior before claiming it" -- platform-aware UI copy, automated test coverage (modulo the still-untestable-without-a-Mac cert-mismatch ObjC++ case), and secure-desktop status -- though this last one specifically still wants that one live confirmation before calling it fully accepted, not just implemented.

### 2026-10-26 — Platform-aware UI copy closed out; scoped (not started) the secure-desktop status item; most of the automated-test-coverage item turned out already done

Scoped all three remaining Phase D §2.1 items before touching code, via a research pass: platform-aware UI copy, automated test coverage, and secure-desktop truthful status.

**Platform-aware UI copy: done.** `HostSetupView`, `PairHostView`, and `SetupScreen` were already correctly branching on `hostPlatform` -- no shared "platform copy helper" exists anywhere in the codebase, and none was needed; the fix matched the existing inline-ternary convention. Three real gaps found and fixed, each a live bug for anyone on a Windows host, not just cosmetic:

- `TerminalView.swift:46` hardcoded "your Ubuntu host" in the pre-connect warning, even though Terminal has worked on Windows since the 2026-10-25 VT emulator landed.
- `MachineListView.swift`'s `machineOSDescriptor()` labeled *any* paired companion "Linux machine" -- stale from before Windows hosts ran a GNOMAD companion too. A paired Windows machine showed "Linux machine" in Your Machines.
- `MachinesScreen.swift`'s app-launch window title was unconditionally "On Ubuntu Desktop" -- same stale assumption, different code path, confirmed by Bud from a live screenshot after the first two fixes were already installed (so clearly a distinct bug, not a regression from this session's own edits).

All three rebuilt via `scripts/linux-cross/assemble-gnomad-app.sh` + `xtool install` (twice -- once for the first two, again once the third was found) and confirmed live on Bud's iPhone: Your Machines now reads "Windows machine" and the app-launch window reads "On Windows Desktop" for rwmedia. `validate_structure.py` clean after each; `swiftc -parse` used for syntax-only confirmation on all touched files (full typecheck isn't possible on this Linux box -- `GnomadUI` needs UIKit).

**Automated test coverage: mostly already done, finish-plan note was stale.** Of the five listed gaps, four already have coverage: legacy host without `platform` and host without `desktopServer` are covered by `GnomadBridgeClientTests.oldCapabilitiesDefaultPlatformAndDesktopServerToLinuxUnsupported`; Windows pair auto-fill and generated credential storage are covered by `CompanionCoordinatorTests.windowsPairingStoresCredentialsPinAndUpdatesTheSavedProfile`. Only the certificate-mismatch ObjC++ comparison remains genuinely untested, and closing it is real new infrastructure, not a quick add: `scripts/tests/test_track_c_bridge.py` only diff-checks source text between the native/Linux-cross `.mm` mirrors -- it never compiles or executes bridge logic -- and no test target anywhere in this repo builds `.mm` bridge files at all. Testing `-session:verifyCertificateWithParams:` for real needs a macOS+Xcode environment, which this Linux dev box doesn't have. The *behavior* itself is already confirmed live (see the 2026-10-26 cert-pin-mismatch entry below), just not under an automated test.

**Secure-desktop truthful status: scoped, not started.** The detection point already exists and is already discarded: `desktop_server/capture.rs:134` hits `E_ACCESSDENIED` on secure desktop but it gets collapsed into a generic `DesktopSessionError::CaptureUnavailable` at `mod.rs:469-472`. More notably, the live per-session capture retry loop (`capture.rs:230-237`, not a one-shot check) already detects and silently retries through secure-desktop transitions mid-connection without reporting that outward at all. Minimal path forward: add a `SecureDesktopActive` error variant from the HRESULT check, expose a live status cell the same way `mirror_geometry` already does in that same function (`capture.rs:221` -- an established shared-state pattern, not a new one), and surface it through `/v1/capabilities` or a session-status field. The iOS side has no existing plumbing for a *live, mid-session* status change to hook into -- `GnomadAppState.phoneDisplayComingSoon` is a pre-connect static capability gate, not dynamic -- so this needs a small new piece of client state too, not just a UI label swap. Not a new subsystem, but a real multi-file change across host and client; deliberately not started this session pending prioritization.

### 2026-10-26 — Full uninstall/reinstall cycle closes the firewall-rule gap; found and fixed a real "uninstall doesn't stop the daemon" bug

Ran a second, deliberate uninstall/reinstall cycle on rwmedia specifically to close two items the first cycle (earlier this file) left open: whether the firewall rule independently disappears during the uninstall gap, and a live post-reinstall phone smoke test.

**Uninstall gap, fully closed this time.** Immediately after `Uninstall-Package -Name "GNOMAD Host" -Force` and before reinstalling, independently checked all three: `schtasks /query /tn GNOMAD` returned "the system cannot find the file specified," `C:\Program Files\GNOMAD` was present but empty, and `netsh advfirewall firewall show rule name=GNOMAD` returned "No rules match the specified criteria." Nothing survives uninstall.

**Real bug found while reinstalling: uninstall doesn't actually stop the daemon.** Reinstalled from the existing MSI (`C:\Users\13125\Downloads\gnomad-host-windows-x64.msi`, the same one from the earlier rebuild cycle) and reverified task/firewall/binaries -- all correct. But `/v1/health` responded *immediately*, before the freshly reinstalled task had even run once (it showed `Ready`, not `Running`). `tasklist /v` showed the response was coming from the *same PID* (`1564`) that had been running before the uninstall -- Windows lets a running process keep serving from its open file handle even after the directory entry backing it is deleted, so `Uninstall-Package` reporting success and the files being gone from `dir` did not mean the daemon had actually stopped. Root cause: `host/packaging/windows/unregister-task.ps1` only ever called `Unregister-ScheduledTask`, which deregisters the task but never stops a currently-running instance of it. Fixed by adding `Stop-ScheduledTask -TaskName 'GNOMAD' -ErrorAction SilentlyContinue` before the unregister call. Killed the orphaned PID 1564 manually to get a clean baseline, then ran the freshly reinstalled task for real (new PID `26496`), confirmed `Running` + healthy.

**Console-window fix re-applied after reinstall.** The MSI used for this cycle predates the earlier `windows_subsystem = "windows"` fix (that fix has only ever been hot-swapped, never baked into an MSI), so the freshly reinstalled `gnomadd.exe` was the old console-subsystem build. Re-hot-swapped the fixed binary on top immediately (stop task, copy, restart) rather than leave that regression live even briefly. The first copy attempt failed with "process cannot access the file" because the task had just been stopped and hadn't released its handle yet; a short retry succeeded.

**Both fixes are source-only as of this entry** -- the console-window fix and the new `Stop-ScheduledTask` uninstall fix both still need to ride a real from-scratch MSI build (CI or local) to be verified end-to-end rather than patched in after the fact via hot-swap. `python3 scripts/validate_structure.py` -> `VALIDATION_OK warnings=0` after the `unregister-task.ps1` change (no Rust/Swift code touched, nothing else to test).

**Re-verified live (2026-10-26, same session):** Bud reconnected from the iPhone against the reinstalled build -- successful, and confirmed no console window appeared, closing out the post-reinstall smoke test and re-confirming the console-window fix survived the reinstall cycle intact.

### 2026-10-26 — Windows console-window bug fixed and hot-swap-verified; potna Desktop failure root-caused to wrong account/port, not cert pinning; Linux primary-mirror architecture decided

**Reboot persistence confirmed.** Bud rebooted rwmedia live; `schtasks /query /tn GNOMAD /v` afterward showed `Status: Running`, `Last Run Time` matching the reboot, with no manual intervention. Closes the tracker's `§1.4` reboot-persistence item.

**New bug found the same round: `gnomadd`'s console window appeared in the foreground after reboot.** Root cause: Task Scheduler's `Interactive` logon type runs the task directly in the live desktop session (not Session 0), and `gnomadd` was a default console-subsystem binary (`tracing_subscriber::fmt()` writing to stdout) -- Windows allocates a console window for any console-subsystem process regardless of whether anything reads it, and in an interactive session that window is visible and can steal focus. (Linux has no equivalent symptom: stdout there is captured invisibly by systemd/journald.) Fixed with `#![cfg_attr(windows, windows_subsystem = "windows")]` at the top of `host/gnomadd/src/main.rs` -- gated to the `windows` cfg, so the Linux build is unaffected. Trade-off worth remembering: Windows has no log-file sink configured today, so this also silences `gnomadd`'s stdout logging there entirely. That logging was previously only ever visible transiently in the unwanted console and never persisted anywhere, so this isn't a regression in practice -- but it means there's currently no way to capture Windows-side gnomadd logs for a future debugging session without adding a file sink first.

**Verification:** `cargo check -p gnomadd` (native) and `cargo check --target x86_64-pc-windows-gnu -p gnomadd` both clean; `cargo test --workspace` all green (26 tests across `session_request`/`terminal`/`windows_primary_mirror` plus the rest of the suite). Built the release Windows binary, `scp`'d it to rwmedia, stopped the `GNOMAD` task (`schtasks /end`), replaced `C:\Program Files\GNOMAD\gnomadd.exe`, and restarted it (`schtasks /run`). `/v1/health` responded normally afterward (`platform: windows`, `desktopServer: supported`), and `tasklist /v /fi "IMAGENAME eq gnomadd.exe"` showed **`Window Title: N/A`** -- no console attached. Bud confirmed visually that nothing appeared on screen this time. **Still open:** this is a hot-swap verification only (GNU cross-build, not a fresh MSI); needs to ride along in the next CI-built MSI for a from-scratch install confirmation eventually -- not urgent, since it's a binary-level fix with no installer changes.

**potna Desktop connect failure, diagnosed and resolved.** Initial hypothesis was a stale certificate-pin mismatch, since the RDP pin-enforcement work had just landed (2026-10-25/26) and `CompanionCertificatePinStore.deleteFingerprint()` is dead code -- never called anywhere, so a stale pin could in principle never clear. Ruled out once Bud shared the actual on-device error, which is explicit and already-handled by the app, not a silent reject: `FreeRDP: Logon failed. (0x00020014)` / "GNOME Remote Desktop requires NLA and its own RDP credentials (`grdctl rdp set-credentials`)." A silent cert-pin auto-reject (confirmed behavior from the 2026-10-26 mismatch test earlier this file) shows no message at all; this one does, and names the real cause.

Root cause: potna's saved host profile in the app was pointed at port `3389` -- gnome-remote-desktop's configured default, which turned out to be *actually bound* by the `modebi-phone` account's own GRD instance, not Bud's. `ss` on potna showed Bud's own `gnome-remote-desktop-daemon` process listening on `3390` instead, because GRD's "negotiate port" behavior bumped it up when it found `3389` already taken by the other account's instance (`grdctl status`, run as `bud`, still reports the *configured* value of `3389`, which is why this was initially confusing -- see `scripts/ubuntu/verify-rdp.sh`'s own comment about this exact gap between configured vs. actually-bound port). `modebi-phone`'s own GRD credential state is unknown and unreachable from this agent -- no passwordless sudo, `/home/modebi-phone/` is permission-denied.

**Architecture decision (Bud, this session): Bud's own already-logged-in desktop session is now the permanent, primary Linux Desktop target, not a dedicated low-privilege account.** Port `3390` "extends the already logged-in session/display." Port `3389` -- a separate account doing a genuine fresh RDP login, e.g. `modebi-phone`'s own instance -- remains supported as an optional alternate mode for anyone who wants a true separate-login session; it is not deprecated, just no longer the default/primary path. No code change was needed for this: `HostSetupView`'s port and username fields are already free-form per saved profile, with no platform-level gating tying Linux hosts to any particular account. The fix is purely operational: Bud ran `grdctl rdp set-credentials` for username `bud` on his own account, and is re-pointing potna's saved profile at port `3390` / username `bud` to match.

This reframes the finish plan's Phase B/C potna migration section and the verification tracker's framing of it, both of which were written assuming `modebi-phone` → `gnomad-phone` rename as *the* intended model for Linux Desktop. That migration remains valid as the optional secondary/fresh-login path, just no longer the primary one; tracker updated accordingly (see `docs/gnomad-verification-tracker.md`).

**Re-verified live (2026-10-26, same session):** Bud finished re-pointing potna's saved host profile at port `3390`/username `bud` with the matching `grdctl`-set password, reconnected, and confirmed Desktop now works. The NLA logon failure is resolved; the primary-mirror architecture decision above is now the live, working configuration, not just a plan.

### 2026-10-26 — Certificate-pin mismatch confirmed live, closing out this phase's last open item

Deliberately tested the certificate-pin mismatch path against a real device, the one
piece of enforcement that had only ever been unit-tested (the Swift-side
`pinnedFingerprintLookup` resolution) but never exercised against the actual ObjC++
comparison in `-session:verifyCertificateWithParams:`, which has no unit-test harness.

`host/gnomadd/src/desktop_server/tls.rs` persists the desktop-server's self-signed
TLS cert/key specifically so the fingerprint stays stable across restarts (the comment
there says as much -- it's what the phone pins after pairing). That made the test
straightforward: on rwmedia, stopped the `GNOMAD` task, renamed the persisted
`cert.der`/`key.der`/`pubkey.der` under `%LOCALAPPDATA%\GNOMAD\desktop-server\` aside as
backups, and restarted. `load_or_generate` found the files missing and generated a fresh
cert with a different fingerprint than the one already pinned on the iPhone from the
original pairing.

Critically, did **not** re-pair before testing -- re-pairing calls `/v1/pair` again,
which would return the host's *current* fingerprint and overwrite the stored pin via
`CompanionCoordinator.pair()`, silently fixing the mismatch before the test could ever
exercise it. Confirmed `restoreSavedPairing`/`selectProfile` (what runs when selecting an
already-paired host to connect) only reads the existing token and never touches the pin
store, so a normal connect attempt was safe to use as the test.

**Result:** attempting a normal Desktop connect with the mismatched cert in place started
to launch, then closed immediately with no certificate prompt -- the expected silent
auto-reject (a stored pin means neither a match nor a mismatch ever shows the TOFU UI,
by design). Restored the original cert/key/pubkey from backup, restarted the task, and
confirmed a normal reconnect succeeded again, round-tripping the host back to its known
state.

Both the match path (every ordinary connect to rwmedia all session, since GNOMAD's
mirror listener is the only RDP path available on Windows 11 Home) and the mismatch path
are now confirmed live. This closes the last open item from the 2026-10-25/26 fix round;
see `docs/gnomad-verification-tracker.md` §2.1 and the Final Exit Criteria section for
the updated record. Automated test coverage for the mismatch comparison itself remains
open -- there's no unit-test harness for the ObjC++ bridge layer in this repo.

### 2026-10-26 — Fresh MSI/iOS rebuild cycle, live retest finds and fixes two real bugs

Rebuilt and reinstalled both sides from HEAD for a genuine live retest, not another
hot-swap: downloaded the CI-built MSI (`Host Windows` run `40274423056`, SHA-256
`f21a238d0b31c9b1b5acdf547592e48dbe61889476eb3a612a3739e992163f9d`, verified matching on
both ends), uninstalled the stale same-version install on rwmedia (`Uninstall-Package`),
and installed fresh (`msiexec` exit `0`). This is the first time the PATH and
loopback-bind fixes from the entry below were exercised live rather than just in source:
in a brand-new SSH session, bare `gnomad --help` resolved on `PATH`, and `/v1/health`
was reachable over Tailscale with zero manual `GNOMAD_BIND` override. Separately rebuilt
the iOS app via `xtool`/`assemble-gnomad-app.sh` from the same HEAD and reinstalled it.

Live retest against these builds: Terminal rendered a real PowerShell session correctly
(no escape-sequence garbage), ordinary mirrored Desktop still worked, the existing
pairing survived the reinstall without needing a fresh code, and Files stayed read-only
-- all as expected. Two things were genuinely broken, both found and fixed the same
round:

- **Not-Desk toggle wasn't actually disabled.** The `windowsPrimaryMirror: false`
  capability override from the entry below only landed in `apps/ios/Gnomad`'s entry
  point -- the native Xcode target, which can't even be built on this Linux box. Every
  build installed this entire session has actually been `GnomadLinuxApp` (the xtool
  cross-build target), whose own `GnomadApp.swift` never got the same override and so
  defaulted `windowsPrimaryMirror` back to `true`. Mirrored the fix into
  `apps/ios/GnomadLinuxApp/Sources/GnomadLinuxApp/GnomadApp.swift`.
- **Home-grid app launches against Windows always reported failure.** Tapping
  Notepad/Calculator visibly launched the app on the PC, but the phone showed "GNOMAD
  Host could not launch the requested application." `host/gnomadd/src/launch.rs`'s
  `ShellLaunchBackend::launch` ran `explorer.exe shell:AppsFolder\{id}` and checked its
  exit status -- but `explorer.exe` hands the request off to the already-running shell
  via IPC and exits with its own, unrelated (commonly non-zero) code; a well-documented
  Windows quirk, not something any of this project's prior sessions had ever actually
  tested against a live device. Switched to `spawn()`, only failing on an actual spawn
  error -- a failed launch can now only mean the process genuinely couldn't start.

Neither bug was caused by this session's earlier changes (`launch.rs` wasn't touched
before today; the native-vs-xtool app-target split predates this session entirely) --
both were just never exercised live until this round's retest.

**Fix verification:** `cargo test --workspace` (20/20), `cargo check --target
x86_64-pc-windows-gnu -p gnomadd` (confirms the Windows-only launch fix compiles), `swift
test --package-path apps/ios/GnomadCore` (161/161, unaffected), `python3 -m pytest
scripts/tests -q` (44/44), `python3 scripts/validate_structure.py`
(`VALIDATION_OK warnings=0`). The `gnomadd` fix was hot-swapped onto rwmedia (GNU
cross-build, not a fresh MSI this time) and confirmed healthy at `/v1/health`; the iOS
fix was rebuilt via `xtool` and reinstalled. **Both fixes re-confirmed live on device:**
the Not-Desk toggle now shows disabled/"Coming Soon" correctly, and Home-grid app
launches (Notepad, Calculator) now report success instead of a false failure.

Also hit and resolved an unrelated local environment issue mid-session: this dev box's
root filesystem filled to 100% (`host/target`, mostly `root`-owned leftover files from
some earlier, unrelated session, had grown to 15G). Freed what could be freed without
`sudo` (bud-owned files), which was enough to get back to 14G free and unblock the one
pytest test that was timing out because of it
(`test_stage_only_deb_contains_gnomad_executable_without_installing`) -- that test now
passes again. The remaining `root`-owned files under `host/target` need `sudo` to clean
up properly; flagged for Bud, not attempted without authorization.

### 2026-10-26 — CI repaired: stale structural-validator reference, broken WiX Environment authoring, and a second cold-build timeout

Bud found three defects that needed fixing before trusting the 2026-10-25 installer changes or calling the branch done:

1. **Structural validator was stale.** `scripts/validate_structure.py` still required the retired `TerminalCoordinatorTests` test name `receivedBytesAppendToOutputAsUTF8`, which the 2026-10-25 emulator rewrite replaced with `receivedBytesRenderOntoTheScreenBuffer` -- the Python suite itself passed (44/44) but the structural check failed on the stale string. Fixed the reference.
2. **The Windows MSI didn't build.** The 2026-10-25 PATH fix authored `<util:Environment>`, but WiX v4/v5 promoted `Environment` into the **core** `http://wixtoolset.org/schemas/v4/wxs` schema -- the `util` extension no longer provides it at all. Verified this by installing the real `wix` CLI (5.0.2) plus the Firewall/Util extensions locally via `dotnet tool install`/`wix extension add`, reproducing the exact `WIX0005: The Component element contains an unexpected child element 'Environment'` error, confirming the Util extension's compiled assembly has no `Environment` symbol at all (only an unrelated `BroadcastEnvironmentChange`), and confirming the error clears once `Environment` drops the `util:` prefix and uses the core namespace. Removed the now-unnecessary `WixToolset.Util.wixext` install/reference from `host-windows.yml`. (Two other local errors, `WIX0389`/`WIX0027` on backslash Windows-style paths, are artifacts of running `wix.exe` on Linux -- the tool itself warns this is unsupported ("all behavior after this point is undefined") -- confirmed by reproducing them even against a fake Windows-style path and confirming they predate this fix, so they were left alone; they do not occur on the real `windows-latest` CI runner.)
3. **A second, previously-undiscovered cold-build timeout.** Fixing (1) exposed that `.github/workflows/contracts.yml`'s pytest step calls `setup-test-host.sh --stage-only`, which runs a cold `cargo build --release` inside a 300-second subprocess timeout -- the identical root cause the 2026-10-24 entry below describes fixing in `host-linux.yml`, but that fix was never mirrored into `contracts.yml`. Added the same Rust-toolchain-setup + release-prebuild step here too.

**Evidence:** all three CI workflows are green on HEAD (`70448ec`): Contract and iOS Core (run `40275114332`), Host Linux (`40274422987`), and Host Windows (`40274423056` -- the first fully green Windows MSI build since the `util:Environment` regression landed). Locally: `python3 scripts/validate_structure.py` -> `VALIDATION_OK warnings=0`; `swift test --package-path apps/ios/GnomadCore` -> 161 tests pass; `python3 -m pytest scripts/tests -q` -> 44 passed.

### 2026-10-25 — Not-Desk re-gated to Coming Soon after a poor-rendering retest; loopback-bind, CLI PATH, cert-pin enforcement, and a minimal VT terminal emulator landed

Bud's live retest of the rwmedia Not-Desk primary mirror (against `9366737`'s remediation, hot-swapped onto rwmedia earlier this session) connected but rendered poorly -- glitchy, wrong-sized -- an improvement over not rendering at all, but still not usable. `apps/ios/Gnomad/App/GnomadApp.swift`'s `windowsPrimaryMirror` capability flag is back to `false` (it was flipped to `true` by `9366737`), and `SetupScreen` now shows "Not-Desk · Primary Mirror (Coming Soon)" with matching subtitle copy for Windows hosts instead of the generic unsupported message (`GnomadAppState.phoneDisplayComingSoon` distinguishes this case from a genuinely unsupported host). Linux's Not-Desk path and all of `9366737`'s backend session/touch-mapping code are untouched -- this is a client-only gate, reversible by flipping one boolean back once rendering is fixed.

Four other finish-plan punch-list items were addressed in the same pass:

- **Loopback-bind default (Windows):** `host/packaging/windows/register-task.ps1` now sets `GNOMAD_BIND=0.0.0.0:8765` via `[Environment]::SetEnvironmentVariable(..., 'Machine')` before registering the task, mirroring the `.deb`'s existing `/etc/gnomad/gnomad.env` behavior (`docs/security.md`). This replaces the ad hoc per-session override used earlier in this project's history. **Source fix only** -- not yet verified against a freshly built/installed MSI.
- **CLI not on PATH (Windows):** `host/packaging/windows/Gnomad.wxs` gained a `util:Environment` element adding `INSTALLFOLDER` to `PATH`; `.github/workflows/host-windows.yml` now installs `WixToolset.Util.wixext` and passes `-ext WixToolset.Util.wixext` to `wix build`. **Source fix only** -- not yet verified against a freshly built/installed MSI. **(2026-10-26: this authoring was wrong and did not build -- see the entry above for the fix.)**
- **Certificate-pin enforcement:** a fingerprint captured during companion pairing (`CompanionCertificatePinStore`) now actually gates the FreeRDP TLS verify callback instead of only being persisted. `RDPConnectionProfile` gained an `id: UUID?` carried forward from `HostProfile.id`; `FreeRDPAdapter` gained a `pinnedFingerprintLookup` closure that resolves a per-connection `.pinnedSHA256` certificate policy; both `GnomadFreeRDPLauncher`/`RDPSessionViewController` bridge copies (the native Xcode path and the xtool/Linux path) gained a `gnomadPinnedCertificateFingerprint` property consulted in `-session:verifyCertificateWithParams:` before any prompt -- a match auto-accepts, a mismatch auto-refuses, neither shows UI; no stored pin falls through to the existing trust-on-first-use prompt unchanged. Two new `RDPClientContractTests` cover the Swift-side resolution; the ObjC++ compare-and-reject path has no unit-test harness in this repo and has not been exercised against a live mismatched/replaced certificate.
- **Minimal VT/ANSI terminal emulator:** `TerminalCoordinator`'s old raw-text `output: String` property (and its single hardcoded `ESC[6n` substring hack) is replaced by a hand-rolled `TerminalScreenBuffer`/`TerminalEmulator` (new files under `GnomadCore/Terminal/`, zero external dependencies -- SwiftTerm was evaluated and rejected: its `Package.swift` declares a custom SwiftPM build-tool plugin plus its own remote dependencies, which would be the first remote SwiftPM dependency ever resolved through the untested xtool/Linux cross-build path, for a feature whose accepted bar is explicitly minimal, not full xterm fidelity). The emulator tracks a real 24x80 cell grid with SGR colors/bold/underline, cursor state, CSI cursor movement/erase, no-ops the DECSET private modes called out in this file's own prior entries (`?9001h`, `?1004h`, plus `?25h`/`?25l` for cursor visibility), and consumes-and-discards OSC sequences -- all parser state, including incomplete escape sequences and incomplete multi-byte UTF-8 characters, persists correctly across WebSocket chunk boundaries. DSR replies now report the real tracked cursor position instead of the old hardcoded `1;1`. A new `TerminalScreenView` (SwiftUI `Canvas`, one draw call per same-attribute run per row, not per cell) replaces the old append-only `Text` in `TerminalView`, hosted inside a `ScrollView([.horizontal, .vertical])` since 80 monospaced columns don't fit an iPhone's width (pan, not zoom, for this pass). Raw per-keystroke input (needed for `vim`/`htop`-style full-screen interactivity) is explicitly deferred; `TerminalCoordinator.sendRaw(_:)` is added now as inert plumbing for that follow-up.

**Tests/evidence:** 17 new `TerminalEmulatorTests`, 2 rewritten `TerminalCoordinatorTests` (now asserting on `screen`, not the retired `output` string), and 2 new `RDPClientContractTests` (pin-lookup resolution) all pass; `swift test --package-path apps/ios/GnomadCore` now passes **161 tests** (144 after the 2 new cert-pin tests, then 161 after the 17 new `TerminalEmulatorTests`; up from the 142 recorded in the entry below). `xtool dev build` and the full `scripts/linux-cross/assemble-gnomad-app.sh` + `xtool install` pipeline succeeded; the rebuilt app is installed on Bud's iPhone ("CJ's iPhone (2)"). Earlier in this same session, `host/gnomadd`/`gnomad-cli` were rebuilt from this branch's tip and hot-swapped onto rwmedia (not a fresh MSI), so the running Windows binaries already include `9366737`'s primary-mirror remediation but **not** this entry's loopback-bind/PATH source fixes, which only take effect through `register-task.ps1`/the MSI, not a binary swap. None of this entry's three Windows-adjacent fixes (bind default, PATH, and a live Terminal retest against the new emulator) have been verified against a freshly built/installed MSI or a live PowerShell session yet.

### 2026-10-25 — Live rwmedia Windows retest: host path healthy; iPhone Desktop and Terminal acceptance remain blocked

Bud retested the installed GNOMAD Windows host (`rwmedia`) from the iPhone. Pairing succeeded without a Windows-account password; GNOMAD launched Notepad into the signed-in Windows desktop session; Files navigation remained read-only; and Windows Phone Display/Not-Desk controls were absent, as intended for a host reporting `displayMode: unsupported`. The host daemon is healthy: the interactive `GNOMAD` task runs `C:\\Program Files\\GNOMAD\\gnomadd.exe` as `RWMedia\\bud` in Session 3, owns `0.0.0.0:8765` and `0.0.0.0:3390`, and host-local TCP checks passed for both ports. The installed firewall rules permit the daemon; this is not a task, listener, app-launch, or basic firewall failure.

**Desktop remains unaccepted:** Notepad launched on the PC but a fresh Desktop session did not become usable on the phone. The next discriminator is the iPhone profile saved by the most recent pairing: port **3390** and a GNOMAD-generated username mean desktop credentials were provisioned and the remaining fault is in the iOS RDP launch/transport/rendering path; port **3389** or the manual Windows username means `/v1/pair` silently succeeded without its optional `desktopServer` credential payload. The host currently permits that degraded success if the desktop listener is not ready, while iOS marks the companion paired but only installs the generated RDP port/username/password/fingerprint when that payload exists. Fix both sides: Windows pairing must return a retryable desktop-starting error instead of nominal success without Desktop credentials, and iOS must not accept a Windows pair lacking them. Do not represent a successful app launch or health payload as a successful Desktop session.

**Terminal remains unaccepted:** the iPhone now receives a real Windows Terminal → OpenConsole → PowerShell PTY, but renders raw ANSI/VT bytes (`ESC[?9001h`, `ESC[?1004h`, cursor/erase/OSC sequences) as visible text. The earlier `ESC[6n` reply patch is necessary but insufficient. The Rust host is correctly relaying a raw PTY and must not strip controls. The iOS client currently appends WebSocket UTF-8 to a SwiftUI `Text`; implement a streaming VT terminal emulator (or explicitly reduce the feature to noninteractive command output) before accepting Terminal. The prompt's `C:\\Users\\13125` directory is expected: the Windows identity is `RWMedia\\bud`, but Windows retained its pre-rename profile directory. Do not migrate or override `USERPROFILE` merely to change the prompt.

**Tests/read-only evidence:** `cargo test -p gnomadd --test pairing` 7/7, `cargo test -p gnomadd --test windows_primary_mirror` 18/18, `cargo test -p gnomadd --test terminal` 4/4, and `swift test --package-path apps/ios/GnomadCore` 142 tests passed. No files or configuration were changed on rwmedia during the diagnostic pass.

### 2026-10-24 — Windows terminal smoke-test failure diagnosed; source fix ready for device retest

The Windows iPhone smoke test passed input (including modifiers/click/right-click/scroll), rotation, background/foreground behavior, touch, and Files navigation/read-only behavior. Terminal failed before a usable PowerShell prompt: the UI rendered `[6n` (the visible portion of ANSI `ESC[6n`), a cursor-position query from the Windows terminal stack that the minimal plain-text client neither handled nor answered. Therefore `whoami` was not run and Terminal remains unaccepted on the tested app build.

`TerminalCoordinator` now detects and removes that query, returns `ESC[1;1R`, and retains partial query bytes between WebSocket frames. A test was added first and failed against the prior behavior; it now passes, as does the full `GnomadCore` suite (134 tests). This is a source-level fix only until a newly built iPhone app is installed and Terminal is retested against the MSI host.

### 2026-10-24 — Windows 11 Home MSI: first live iPhone pairing and desktop session

The transferred `gnomad-host-windows-x64.msi` installed successfully on Bud's Windows 11 Home PC (`msiexec` exit `0`; SHA-256 `aef824e20618f8432bad6ece093f333f96912ee119d038b92a107a2cbf996fb6`). Live inspection confirmed `%ProgramFiles%\\GNOMAD` contains `gnomad.exe` and `gnomadd.exe` (plus the task scripts, with no legacy Modebi binaries); exactly one `GNOMAD` task is running as `bud`, using an Interactive logon trigger, Limited run level, and `C:\\Program Files\\GNOMAD\\gnomadd.exe`; and exactly one enabled inbound `GNOMAD` firewall rule permits TCP 8765/3390 on the Private profile with `LocalSubnet` remote scope.

The first pairing attempt exposed an installer/runtime configuration defect: `gnomadd` was healthy but bound its companion API to `127.0.0.1:8765`, so the iPhone could not reach it over Tailscale. The user-level `GNOMAD_BIND` was set to `0.0.0.0:8765` and only the `GNOMAD` task was restarted. Health then succeeded locally and from potna to `http://100.117.28.55:8765/v1/health`, returning `service: "gnomadd"`, `platform: "windows"`, and `desktopServer: "supported"`. The installed CLI works when called by full path (`& "$env:ProgramFiles\\GNOMAD\\gnomad.exe" pair`); bare `gnomad pair` is not on the Windows PATH. Bud generated a fresh one-time pairing code and confirmed the iPhone reached the installed Windows host's Desktop session successfully, without using the Windows-account password.

**Remaining before Windows acceptance:** record authenticated `/v1/capabilities`; test typing/modifiers/click/right-click/scroll/rotation/backgrounding; Home-grid app launch, Terminal, Files, touch, secure-desktop behavior; reboot/logon persistence; controlled uninstall/reinstall cleanup; and enforce or remove the certificate-pin claim. The loopback default and missing PATH are release UX/configuration defects to fix and regress before publication.

### 2026-10-24 — Linux packaging-test timeout fixed; Windows MSI transferred; installation pending

Windows Host CI run `40102865142` passed the targeted Windows desktop-server pairing regression, `cargo test --workspace`, release binary build, WiX v5 install, MSI build, and artifact upload. The MSI is `/tmp/modebi-gnomad-msi/gnomad-host-windows-x64.msi` (4,505,600 bytes; SHA-256 `aef824e20618f8432bad6ece093f333f96912ee119d038b92a107a2cbf996fb6`) and was transferred to `C:\\Users\\13125\\Downloads\\gnomad-host-windows-x64.msi`; the remote SHA-256 matches. The target was confirmed as Windows 11 Home build 26200, and the SSH token is elevated. The exact-name GNOMAD scheduled task and firewall rule were absent before installation. Bud approved the MSI's existing inbound firewall scope: TCP 8765 and 3390, Private profile, LocalSubnet only. The initial nested-PowerShell wrapper attempt produced no installed state and only a BOM-only log; it did not capture the MSI exit code. `C:\\Users\\13125\\Downloads\\gnomad-install.log` contains only a UTF-16 BOM (2 bytes); The initial nested-PowerShell attempt did not capture the MSI exit code. A corrected `cmd /v:on` invocation returned `MSIEXIT=0`; the verbose retry log confirms installation success (`MainEngineThread is returning 0`). The product is now installed; verification follows.

Host Linux CI run `40102865098` failed at **Python tests** after Rust workspace tests passed: `scripts/tests/test_gnomad_host_cli.py::test_stage_only_deb_contains_gnomad_executable_without_installing` hit its 300-second subprocess timeout. The test invokes `setup-test-host.sh --stage-only`, which runs a clean `cargo build --release -p gnomadd -p gnomad-cli`; the workflow had built only the debug/test profile, leaving the cold optimized build inside the bounded Python test. The output stopped while compiling dependencies. Root cause: release compilation was coupled to the test's 300-second subprocess budget, not a packaging assertion or install attempt. Added an explicit release prebuild step before Python tests so the smoke test reuses the completed artifacts. Host Linux run `40104923028` then passed Rust workspace tests, release prebuild, Python tests, and structural validation (10m43s total).

**Next:** install the transferred MSI on the approved Windows 11 Home PC; verify installed binaries, the `GNOMAD` scheduled task, and the exact firewall rule. If installation fails, record the exact error here before changing the installer.

### 2026-10-23 — Phase D started: backward-compatible host and pairing wire models; remaining iPhone integration open

Implemented the initial Phase D model boundary in `GnomadCore`: `HostPlatform` (`linux`/`windows`), optional `HostProfile.hostPlatform` (legacy profile decoding remains supported), optional `PairResponse.desktopServer`, and decoding of `platform`/`desktopServer` in capabilities with conservative defaults (`linux`/`unsupported`) for older hosts. Host profile edits preserve the platform value. Added tests for optional Windows pairing fields, old capability payloads, and Windows capability decoding.

**Verified:** `swift test` in `apps/ios/GnomadCore` passed 132 tests after the three new cases were added. `scripts/validate_structure.py` returned `VALIDATION_OK warnings=0`; `git diff --check` passed. The run emitted one pre-existing Swift 6 warning in `ConnectionCoordinatorTests.swift` about a mutated captured variable. No iOS SDK build or device test was run.

**Initial model-only status (superseded by the Phase D partial entry below):** at that point pair credential/fingerprint storage, platform-aware UI, and gating had not been implemented. Certificate enforcement by `FreeRDPAdapter` remains outstanding; do not claim that the persisted fingerprint is enforced or suppresses the unknown-certificate prompt.

### 2026-10-23 — Phase D partial: paired Windows RDP credentials and host setup guidance added; acceptance still open

Beyond the wire-model work, `/v1/pair` responses carrying `desktopServer` now store the generated RDP password and certificate fingerprint in separate host-scoped Keychain services, persist port/username/NLA/platform into the host profile, and refresh `GnomadAppState` from the updated profile store after pairing. The host setup UI offers a Linux/Windows picker and a Windows installer command; the pairing guide's host copy follows the selected platform. `GnomadAppState.phoneDisplayAvailable` already requires `displayMode == "supported"`, so unsupported hosts do not see Phone Display controls. Added a coordinator test proving profile/credential/pin persistence after Windows pairing.

**Verification:** `swift test` in `apps/ios/GnomadCore` passes 133 tests, including the Windows-pair persistence case. It emitted the existing captured-variable Swift 6 warning in `ConnectionCoordinatorTests.swift`. The first build attempt exposed that the Apple-only `SecurityKeychainAccess` type is absent on Linux; a Linux-only throwing placeholder now allows the core package tests to compile (real Apple builds continue using Security.framework). `scripts/validate_structure.py` returned `VALIDATION_OK warnings=0`, and `git diff --check` passed. No iOS SDK build/device test was run.

**Still not complete:** secure-desktop waiting status (the current host API exposes no secure-desktop field, so no truthful UI state can be driven); shared platform-aware copy helper and broad Ubuntu-string routing; certificate fingerprint enforcement by FreeRDP; and Windows/Ubuntu iPhone device acceptance. Fingerprint persistence is not pin enforcement and unknown-certificate prompt suppression is not claimed.

### Current task tracker (reconciled 2026-10-24)

This tracker is the current queue across `docs/2026-10-23-modebi-scrub-plan.md`, `docs/2026-10-23-gnomad-windows-host-plan.md`, and `docs/gnomad-finish-plan.md`. Historical sections below are evidence from their dates, not current acceptance.

### Next / remaining

1. **Phase D — iPhone Windows support (in progress, partial implementation):** wire models, paired credential/fingerprint persistence, profile port/username/platform fill, live profile refresh, host-type setup picker/Windows installer command, platform-specific pairing-guide copy, and existing unsupported-display gating are implemented. Remaining: shared platform-aware copy across other UI, secure-desktop state (host API currently has no field), enforce persisted certificate pins in FreeRDP, and build/device-test paired Windows + Ubuntu hosts. This phase is not accepted until real device acceptance completes.
2. **Scrub plan:** Phase A/B/C implementation appears present in this checkout per finish plan, but reconcile against the plan and run gates; complete Phase F living docs/guard where outstanding. Do not alter dated history. Resolve open App Store Connect/bundle record and Windows firewall/signing assumptions if not already decided.
3. **Windows host plan:** CI, MSI installation, installed-file/task/firewall inspection, companion health, and the first iPhone desktop session are now evidenced on Windows 11 Home. Remaining: authenticated capability record; input/rotation/background/touch; Home launch, Terminal and Files; secure desktop; reboot persistence; controlled uninstall/reinstall; and only then an observed compatibility row.
4. **Phase D → E integration:** verify GNOMAD's persisted pin is actually enforced by the linked FreeRDP engine before claiming prompt suppression/pinning; coordinate cert-fingerprint normalization with the Windows host.
5. **Existing acceptance debt:** Windows 11 Home now has a first interactive `desktopServer: supported` health result and live iPhone desktop session, but not the broader product journey, reboot/uninstall, certificate-pin, or Ubuntu comparison acceptance. Other historical device checks stay dated and are not substitutes.

### Completed / evidenced

- Windows host Step 2 Part F promotion and Linux/Windows workspace tests, as recorded in the 2026-10-23 log below.
- GNOMAD name scrub Phases A–C are described as completed in `docs/gnomad-finish-plan.md`; verify those claims with current gates before final sign-off.


## Windows host handoff (consolidated from HANDOFF-windows.md)

# GNOMAD for Windows: handoff

This file tracks Windows host implementation and acceptance. Historical log entries below intentionally preserve the names and status reported at the time.

## Current status

- The Windows host implementation and Phase E/F packaging/docs work are present in this checkout; do not infer release or live-host acceptance from source files alone.
- Windows execution gates remain: run `cargo test --workspace` on `windows-latest`, build and inspect the MSI with WiX, then install on Windows 11 Home in an interactive user session and verify the logon task, pairing, firewall scope/removal, and real phone connection.
- Windows 11 Home now has first-pass hands-on evidence: MSI install, task/firewall inspection, Tailscale-reachable companion health, generated-code pairing, and a successful iPhone desktop connection. Treat this as a smoke test, not full Windows acceptance: reboot/uninstall and broader device behavior remain open; secure-desktop behavior remains unverified and unsupported by product claim.
- Installer model: x64 MSI in `%ProgramFiles%\\GNOMAD`, with Windows Installer custom actions registering/unregistering the per-user interactive `GNOMAD` logon Scheduled Task; `scripts/install.ps1` starts it and runs pairing. MSI adds one inbound TCP 8765/3390 rule restricted to Private/LocalSubnet and removes that firewall component on uninstall.
- Installer release assets are expected from `bud-diaz/paper-packs` release `gnomad`: `gnomad-host-windows-x64.msi` and matching `.sha256`, plus `install.ps1`.
- Public name GNOMAD. Windows supports mirror-mode desktop only; secure-desktop input/capture remains unsupported. Preserve the history below as historical evidence, not current proof.

## Windows acceptance gates

1. Windows 11 Home interactive test: install, `gnomad pair`, reboot/logon task restart, and persistent pairing.
2. Confirm `/v1/capabilities` and phone pairing/desktop behavior against the installed release binaries.
3. Confirm MSI uninstall removes the firewall rule and the per-user task is cleaned up; document any task cleanup required by the installer.
4. Add a compatibility row only for observed platform/device behavior.

## Log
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


## Previous handoff history

## 2026-10-23 — Windows host, Step 2 Part F done: desktop_server module promoted from the spike into modebid

The Windows-host thread lives entirely in **`HANDOFF-windows.md`**, not here; this is just a pointer so it isn't missed. Full account, including two real bugs found and fixed (a `tokio::spawn`/`Send` issue with IronRDP's display-update trait object, and a Unix control-socket close-with-unread-data bug that predates this session but was only now caught by actually running `cargo test --workspace` on Linux) and an environment finding (DXGI Desktop Duplication needs an interactive desktop session, which an SSH-driven process doesn't have), is in that file's Log section, newest entry first.

Short version: `host/modebid/src/desktop_server/` now exists, `desktopServer` reports real status instead of a hardcoded `unsupported`, `/v1/pair` returns real per-device RDP credentials that rotate on re-pair, and `cargo test --workspace` is green on both potna (Linux) and Bud's Windows laptop (verified directly over SSH this session, not by asking Bud to run commands). **Not yet verified:** `desktopServer: supported` and a real iPhone connection against the new listener, both of which need Bud at his own interactive Windows desktop (SSH can't reach DXGI). Step 3 (iOS app awareness) and Step 4 (packaging/CI/docs) remain out of scope for this pass per Bud's decision.

## 2026-10-22 (continued) — Settings screen polish after live feedback: Appearance/Help & diagnostics made genuinely collapsible, section order changed

Bud confirmed the theme system looks good live, then asked for two Settings
changes: (1) make the Appearance and Help & diagnostics windows
collapsible (Appearance closed by default, Help & diagnostics open by
default), (2) reorder sections to Connections / Viewer / Appearance / Help
& diagnostics / About GNOMAD.

Added a real structural collapse, not just a content swap: `GnomadWindow`
(`GnomadWindowChrome.swift`) gained `showsContent: Bool = true` -- when
`false` it renders the title bar only, skipping the divider and body
entirely (no residual empty padded strip). `GnomadGroup`
(`GnomadFormControls.swift`) forwards it. `SetupScreen.swift` gained
`isAppearanceExpanded` (`false` initial) / `isHelpExpanded` (`true`
initial) `@State`, wired to each group's minimize/maximize controls via the
same `toggle(_:)` + `withAnimation`/reduce-motion pattern `MachinesScreen`
already uses for its own expand/collapse rows -- no new abstraction
invented. Reordered the `body`'s section list to
connections/viewer/appearance/help/about.

**Verified:** `ModebiUI` typechecks clean against the real iOS SDK (same
pre-existing unrelated `NSLock` warning, nothing new). Full native build
via `assemble-modebi-app.sh` succeeded; `xtool install` to Bud's connected
iPhone succeeded. **Not yet done:** live visual confirmation from Bud that
Appearance opens closed, Help & diagnostics opens open, the new order is
correct, and collapsing/expanding animates smoothly without disturbing
scroll position.

## 2026-10-22 — Multi-theme system implemented per `docs/Multi-Theme-System.md`: six themes, Settings UI, persistence/migration, typechecks clean; native build running, device install still pending a connected iPhone

Implemented the full theme system the spec in `docs/Multi-Theme-System.md`
calls for: Field Notes (new default), Ubuntu Classic (preserved original
look), Evergreen, Afterhours, Ultraviolet, Signal.

**Architecture (`apps/ios/ModebiUI/Sources/ModebiUI/DesignSystem/`):**
`GnomadTheme.swift` (new) defines `GnomadThemeID` and the full semantic
token struct (`GnomadTheme`) with all tokens the spec requires --
backgrounds, typography, interactions, borders, status, navigation, window
chrome, terminal UI, overlays, plus the two themed gradients. Five themes
are built via a single `derived(...)` formula from the nine core hex values
each spec entry supplies (systematic darken/lighten/mix/hue-preserving-tint
helpers, documented in `docs/THEMES.md`); Ubuntu Classic is hand-set to the
*exact* pre-existing `GnomadPalette` literals instead, per the spec's "do
not approximate the preserved theme" requirement. `GnomadThemeStore.swift`
(new) is the `@Observable` store owning the active theme, with
`.shared` as the live singleton.

**Zero-call-site-change migration, the key decision:** rather than touch
all ~217 `GnomadPalette.xxx` call sites across ~23 feature files,
`GnomadPalette.swift`'s `static let` constants became `static var`
computed properties forwarding to `GnomadThemeStore.shared.current`. Every
existing screen now repaints on theme change automatically with no
`@Environment` plumbing added anywhere except the new Settings UI itself.
Swift's Observation runtime tracks the property read through that
indirection the same as a direct access. Hit a real Swift 6 strict-concurrency
snag making this work: `GnomadThemeStore` could not be `@MainActor` (several
existing free-standing `private var` helpers, e.g. `ActivityScreen.swift`'s
`terminalPrompt`, read `GnomadPalette` from a non-actor-isolated context and
would have needed `@MainActor` added individually). Fixed by keeping the
store actor-*unannotated* and marking only `shared` `nonisolated(unsafe)` --
safe in practice since mutation only ever happens from a SwiftUI button
action and reads only ever happen from `View.body`, both already
main-thread-only at runtime.

**Settings UI:** new `appearance` section in `SetupScreen.swift` (Settings
-> Appearance, "Make GNOMAD feel like yours"), a `GnomadThemePreviewCard`
per theme (new component) -- each card renders its *own* theme's tokens for
the miniature window/terminal-prompt/button preview (never the currently
active theme), with a checkmark selection indicator tinted in that theme's
own primary (not color alone, per the spec's accessibility note). Selecting
calls `themeStore.select(id)`, which applies immediately and persists;
nothing here touches `ModebiAppState`, navigation, or any RDP session.

**Persistence/migration:** `modebi.selectedThemeID` in `UserDefaults.standard`.
New installs default to Field Notes. Installs upgrading from before this
system existed default to Ubuntu Classic instead (detected via the presence
of any of four pre-existing legacy preference keys a prior build could only
have written by actually being used -- `HostProfileStore`'s saved-profiles
key, `SessionHistoryStore`'s key, the input-mode default, or the App Lock
preference -- documented in full in `docs/THEMES.md`). `GnomadThemeStore.shared`
is read eagerly in both `@main` App structs' `@State` so the saved theme
resolves before `WindowGroup` composes its first frame -- no flash.

**Brand protection:** `GnomadPalette.hoodGradient` and `GnomadMascot.swift`'s
hex literals are untouched and stay fixed regardless of theme, verified by
reading both files -- the logo/mascot renders identically in all six themes.

**Deliberately out of scope, documented as a known limitation in
`docs/THEMES.md` "Unthemed surfaces":** the native in-session Node/viewer
overlay (`ModebiFreeRDPDiagnosticSessionViewController.m`, mirrored across
both app targets) keeps its own hardcoded Ubuntu Classic
`ModebiGnomad*Color()` helpers regardless of the active SwiftUI theme --
it's a UIKit view controller outside the SwiftUI hierarchy the theme system
threads through, and wiring it up would mean passing hex values across the
session-launch boundary into Objective-C under an existing
mirror-must-match test. Actual remote/RDP desktop pixels are, as always,
never touched by anything here.

**New tests:** `apps/ios/ModebiTests/GnomadThemeTests.swift` -- registry
(six themes, unique IDs, Ubuntu Classic exact-value checks, display names),
persistence/migration (round-trip, invalid ID falls back safely, each of
the four legacy keys alone triggers migration, re-selecting the same theme
doesn't rewrite defaults, selecting doesn't touch unrelated preferences),
and a `GnomadPalette`-reflects-the-active-theme integration check.

**Verified:** `ModebiCore` and `ModebiUI` both typecheck clean against the
real iOS SDK via the linux-cross `swiftbuild` quick-path recipe (only the
same pre-existing unrelated `NSLock` warning). `ModebiTests` itself only
builds/runs via the Xcode scheme (`xcodebuild test -scheme Modebi`, macOS/t640
-only in this sandbox) or a future `xtool`-driven on-device test pass -- not
executed here; the typecheck above is the strongest verification available
in this Linux sandbox short of that. Full native build
(`scripts/linux-cross/assemble-modebi-app.sh`) kicked off against the
already-built `~/freerdp-ios-spike-linux/FreeRDP` checkout from prior
sessions, to stage an installable `.app` for `xtool install` once Bud's
iPhone is connected again -- see the next entry/commit for its result.

**Update, same session, phone connected:** `xtool install
apps/ios/ModebiLinuxApp/xtool/ModebiLinuxApp.app` succeeded on Bud's
iPhone (`CJ's iPhone (2)`) -- "Successfully installed!" through
unpack/provision/sign/package/install/verify. **Not yet done:** no live
visual confirmation from Bud yet that Settings -> Appearance shows all six
themes correctly, that switching applies immediately without disrupting
navigation, or that Ubuntu Classic genuinely looks identical to the old
pre-theme appearance on the actual device. `xcodebuild test` still not run
(no macOS available in this sandbox) -- the SDK typecheck remains the
strongest automated verification available here. The native viewer-overlay
limitation is unresolved, by design, not oversight.

## Next fix — newly launched windows open on physical primary, not Phone Display

**Priority:** fix initial window placement in extended Phone Display sessions. Bud confirmed that tapping Files on the **phone's** newly visible dock launched a **fresh** Files window on the physical primary `HDMI-2`, not the virtual phone output `Meta-0`. The window *can* be displayed on the phone: focusing it on the host and pressing `Super+Shift+Right` moved it there. This is a placement problem, not a missing dock, broken RDP framebuffer, or inability to move windows. GNOMAD's `gtk-launch` path has no monitor-placement parameter; do not assume a phone dock launch automatically targets its own monitor or that GNOME places new windows at the pointer.

**Next investigation/acceptance:** trace whether this happens for GNOME Dock launches, GNOMAD companion `gtk-launch`, or both; record app/window IDs and selected/focused monitor before and after a fresh launch. Find the smallest GNOME/Wayland-compatible way to target the **newly created window** to `Meta-0` without moving pre-existing windows or changing the physical primary. Test a fresh Files launch from the phone and a companion-launched app, plus mirror mode and a disconnected/reconnected session. Keep any compositor/window-control mutation behind an explicit consent and rollback gate; a hand-built `ApplyMonitorsConfig` call previously crashed GNOME Shell. Do **not** conflate this issue with the still-parked exact-resolution/orientation/scale feature. The dock lifecycle fix is committed but its staged `.deb` has **not** been installed or live-tested yet.

## 2026-10-22 — Reboot test planned: Remote Login as a boot-autostart bootstrap for `modebid`; plus corrected pairing-token/daemon-restart mechanics

Research-only session, no code changes, triggered by Bud asking whether Modebi could change aspect ratio/resolution live while connected. Captured here because Bud is about to reboot potna to test the boot-autostart finding below and wants a Claude Code cloud session to pick this up with full context.

**Live display-mode/resolution switching (feasibility only, no action taken, deferred):**
- Two mechanisms exist. (1) `host/modebid/src/display.rs`'s GRD mirror↔extend mode switch restarts `gnome-remote-desktop.service` and explicitly refuses (`409 display_client_connected`) while any RDP client is already connected -- so it can only run before `connect()`, never mid-session. (2) The FreeRDP DISP virtual channel (`ios_send_monitor_layout`, `FreeRDPAdapter.resize(width:height:)`, `ModebiFreeRDPLauncher.resizeActiveSessionToWidth:height:`) genuinely resizes mid-session with zero disconnect, already fires in production on device rotation, and has an unused-but-wired arbitrary-resize API -- but has never been tested against real GRD, and the one adjacent real-device data point (a connect-time portrait request silently overridden by GNOME's *mirrored* session) is a bad sign specifically for mirror mode, not necessarily extend mode.
- Net: a true "change aspect ratio while connected, revert on disconnect" feature needs the session to start in `extend` mode (decided pre-connect) and then drive the already-coded-but-device-unverified DISP live-resize mid-session. Bud deferred this -- no plan/implementation needed right now; revisit as its own feasibility spike if/when it becomes an active task.

**Pairing-token mechanics, corrected (an earlier claim in this file was wrong):** `PairingManager`'s active token hash is persisted to disk (`token.json`, reloaded on daemon startup), so a `modebid` restart does *not* invalidate an already-paired phone. Issuing a new code via `modebi pair` only creates a *pending* code in memory -- it never touches the active token. The active token only changes once a newly-issued code is actually exchanged via `POST /v1/pair`. So "running `modebi pair` silently invalidates the phone's stored token" is only true if the new code is actually used to complete a new pairing, not merely issued.

**Boot-autostart investigation -- SUPERSEDED, plan was dead on arrival, see correction below.** Original hypothesis (kept here struck through for the record, not because it's still live): `modebid.service` is `systemd --user enabled`/`WantedBy=graphical-session.target`, lingering is on for `bud`, but GDM auto-login is deliberately *not* configured, so after a cold boot `modebid` stays down until someone logs in. Proposed bootstrapping that via a Remote Login (port 3389) connection as `bud` right after a cold boot, reasoning that it would both satisfy the password gate and start the real graphical session that auto-starts `modebid`.

**Correction, same session, before the reboot even happened:** missed on first pass that this file *already* has a decisive, dated entry on exactly this ("Port 3389 (GDM Remote Login): investigated at length, confirmed not client-fixable, left alone" -- see the `## 2026-10-20 -- GNOMAD off-WiFi connectivity + phone-display mode` entry below). Live host-journal evidence there showed a TLS/NEGO handshake failure and `Failed to peek routing token: Cancelled` -- **GDM's own routing-token resolution failing server-side**, which `libfreerdp`'s client-side redirect handling explicitly cannot work around. That's not a per-scenario quirk (cold boot vs. already-logged-in) -- it's a `gnome-remote-desktop`/GDM-side bug that makes 3389 unusable from this client full stop. Bud confirmed live, before rebooting to test the hypothesis above, that the same 3389 connection issue is still unresolved. **The Remote-Login-bootstrap idea is dead; do not pursue it further or build any UI hint around it.**

**Where this actually leaves boot-autostart:** with 3389 off the table and 3390 (mirrored sharing) requiring an existing session to mirror, there is currently **no remote way to bring `modebid` up after a cold boot without either GDM auto-login (which Bud explicitly doesn't want -- removes the password gate) or someone physically logging in at the console.** That may just be the correct, secure status quo for this threat model rather than a bug to fix -- flagging as an open question for Bud rather than assuming either way. One narrower, not-yet-discussed option if partial pre-login reachability is ever wanted: re-point `modebid.service` at a boot-time target (e.g. `default.target`, which starts at boot via lingering) instead of `graphical-session.target`. This would make the daemon's health/pairing endpoints reachable immediately at boot, but app-launch/terminal/files would still stay dark until a real `DISPLAY`/`WAYLAND_DISPLAY` exists, i.e. until someone actually logs in at the console -- so it only buys partial value and was deliberately not done absent a concrete need for it.

## 2026-10-22 (continued, later) — Dock-placement auto-enable mechanism confirmed working live; a real bug found and fixed in `extension.js` itself (`import {Main}` -> `import * as Main`); final correction logic still unverified pending one more logout

Direct continuation of the entry below. Bud logged out and back in (accepting the known risk -- no reliable remote-GDM-login path back in, confirmed only possible because he was physically at the host). Confirmed live:

- The new `modebid` (installed via `sudo dpkg -i`, confirmed by `strings` match against the locally-built binary) auto-enabled `gnomad-dock-placement@gnomad` within moments of starting, exactly as designed: `journalctl --user -u modebid.service` showed `dock placement enabled by default for this desktop session`, and `gnomad dock-placement status` confirmed `Enabled: Yes`. The marker file (`~/.local/state/modebi/dock-placement-default-applied`) was written. **The auto-enable mechanism itself is now proven live, not just unit-tested.**
- But `status` also showed `State: ERROR`. `journalctl` pinpointed a real, pre-existing bug in `extension.js` (from `df00172`, never live-tested before today -- exactly the gap `docs/dock-relative-placement.md` already flagged): `SyntaxError: The requested module 'resource:///org/gnome/shell/ui/main.js' doesn't provide an export named: 'Main'` at line 6. The file did `import {Main} from '...'` (a named import), but `ui/main.js` has no single `Main` export -- it exports dozens of individual bindings (`layoutManager`, `extensionManager`, etc.) directly. Confirmed against the actual GNOME Shell 50.1 source on GNOME's GitLab (fetched `js/ui/main.js`, `js/extensions/extension.js`, and `js/misc/extensionUtils.js` directly) before touching anything, rather than guessing twice: `ui/main.js` has no `Main`/default export at all but does export `layoutManager` and `extensionManager` by name; separately confirmed line 7's `import {ExtensionState} from '.../misc/extensionUtils.js'` was already correct as written (that module does export `ExtensionState`) and did not need touching. Fixed with a one-line change to a namespace import: `import * as Main from 'resource:///org/gnome/shell/ui/main.js'`.
- Copied the fix directly to the live system file (`sudo cp`, confirmed byte-identical to the repo source) and tried `gnome-extensions disable`/`enable` to get a fast read on whether it cleared -- it didn't, and no new `SyntaxError` appeared in the journal on the retry either. This is itself a real, useful finding: GJS/GNOME Shell caches a module's failed import for the life of the Shell process; toggling the `enabled-extensions` gsettings list does **not** force a re-import, only a genuine Shell restart does -- and (per every entry in this file touching the topic) there is no safe in-place Shell restart on this Wayland desktop, only a full logout/login. Bud chose to hold off on a second logout for today rather than clear it immediately.
- Re-staged `modebi-host_0.1.0_amd64.deb` with the `extension.js` fix included (confirmed via `dpkg-deb --fsys-tarfile` that the packaged copy contains the namespace-import line) via `scripts/ubuntu/setup-test-host.sh --stage-only`. **Not yet installed** -- the currently-installed package still has the old broken `extension.js`; the live system file was hand-patched directly (see above) as a faster path to the live diagnosis, so the live file and the newly-staged package now agree, but neither has been through `dpkg -i` with this exact fix bundled together with the auto-enable code as one coherent release yet.

**Verified:** `cargo test -p modebid --manifest-path host/Cargo.toml --offline` all green (unaffected -- this bug was in GJS, not Rust, so no Rust test could have caught it); `pytest scripts/tests -q` 39/39; `validate_structure.py` clean.

**Not done, next steps:** next time anyone logs out and back in on potna (for any reason), check `gnomad dock-placement status` -- expect `State: ACTIVE`, not `ERROR`, now that the real bug is fixed. Only then is it meaningful to run the actual validation Bud asked for originally: reconnect extended Phone Display and try the shift-click-for-a-new-window-of-an-already-running-app repro (`docs/dock-relative-placement.md`'s own validation steps: a phone-dock tap and a physical-dock Shift-click, confirming each new window lands on the tapped dock's own monitor). The window-placement *correction* logic (`placement.js`) itself still has never been exercised live even once -- today only got as far as confirming the extension now *loads* without erroring; the actual dock-click-to-monitor correlation and `window.move_to_monitor()` call remain unverified by a real repro.

## 2026-10-22 — Dock-relative window placement flipped from opt-in to enabled-by-default (code + stage-only build; NOT installed, NOT live-verified -- Bud is remote-only this session)

Bud's shift-click-for-a-new-window-of-an-already-running-app repro (the top "Next fix" item, confirmed earlier in this same session) turned out to already be solved: `gnomad-dock-placement@gnomad` (`df00172`, 2026-10-20) was already written, committed, and installed on potna -- just never enabled, by design (opt-in CLI, `gnomad dock-placement enable`). Bud then asked to make it the default instead of a manual step.

**New `host/modebid/src/dock_placement.rs`:** a `DockPlacementDefaultService` that `main.rs` now calls once via `tokio::spawn` right after the HTTP/control listeners bind (never blocking server startup). It's a one-time-ever flip, tracked by a marker file (`$XDG_STATE_HOME/modebi/dock-placement-default-applied`, mirroring `display.rs`'s own restore-record convention): if the marker exists, do nothing at all (not even an `is_visible` check) -- this is what guarantees a user's own later `gnomad dock-placement disable` is never silently undone. If no marker, check whether GNOME Shell can see the extension yet (`gnome-extensions info`, same check the existing CLI already does); if not visible, do nothing **and leave the marker unwritten**, so the next `modebid` startup/login gets another chance -- this is what makes it actually automatic once Bud eventually logs back in, with zero manual CLI step. If visible, call `gnome-extensions enable` once and write the marker either way (success or failure), since a failure is still a completed first-contact decision, not something to retry forever.

**Verified:** 4 new tests in `host/modebid/tests/dock_placement.rs` (not-yet-visible leaves no marker and never calls enable; visible+success writes marker; visible+failure still writes marker; an existing marker short-circuits before touching the backend at all -- this last one is the one that actually proves a user's manual disable survives a daemon restart). `cargo test -p modebid --offline`: all tests pass (14 existing `display.rs` + 4 new + everything else, unaffected). `cargo fmt --all -- --check` clean. `python3 -m pytest scripts/tests -q` 39/39; `validate_structure.py` clean. Updated `README.md` and `docs/dock-relative-placement.md` to describe the new enabled-by-default behavior (the CLI still exists for manual status/override). Staged (not installed) `modebi-host_0.1.0_amd64.deb` via `scripts/ubuntu/setup-test-host.sh --stage-only`; confirmed via `strings`/`dpkg-deb -c` that the staged binary and package actually contain the new code/strings and the extension files.

**Deliberately not done this session:** did not `sudo cp --remove-destination`-install the new `modebid` binary or restart the live `modebid.service`, and did not log out/in -- Bud confirmed he's purely remote via his phone's Phone Display session right now, and this repo's own established rule is to never restart/install while a phone session might be active (logging out would additionally strand the session with no one at the host to sign back in). The live, running `modebid` on potna right now still predates this change. **Next, once Bud (or anyone) is physically at the host:** install the staged `.deb`, log out and back in (lets GNOME Shell discover the extension -- same requirement as always), confirm the new `modebid` auto-enables it within moments of that login with no CLI command needed, then actually exercise the shift-click repro live (a phone-dock tap and a physical-dock Shift-click on an already-running app) to verify the placement *correction* itself, which -- independent of this auto-enable work -- `docs/dock-relative-placement.md` still correctly flags as never having been live-verified at all.

## 2026-10-22 — The "grey bar" finally identified and killed (it was FreeRDP's own vendored session toolbar); Not-Desk fill-screen now reclaims the space; two-finger-tap-as-right-click added; all four confirmed live by Bud

Bud discovered the long-running "grey bar" mystery (see the chain of entries below, 2026-10-17/18) by just tapping it: left side opens the keyboard, right side disconnects. That's `_session_toolbar` in `RDPSessionViewController.mm` -- the vendored FreeRDP `UIToolbar` from `RDPSessionView.xib` (Keyboard/ExtKeyboard/Disconnect icons on a `blackTranslucent` background, which is why the buttons themselves were invisible). It's shown unconditionally in `-sessionBitmapContextWillChange:` unless `ui.hide_tool_bar` is set, which nothing in this codebase has ever set -- so it's been there, functional but invisible, the whole time. None of the four earlier "fix the grey bar" rounds (keyboard accessory toolbar, SwiftUI `.black.gradient` backdrop, `UINavigationController` nav bar) were this -- they were all real, separate cosmetic issues; this was the actual bar Bud kept pointing at.

**Fully redundant, so removed rather than restyled:** the bottom GNOMAD Node already exposes Keyboard toggle and Disconnect (plus more) via `ModebiFreeRDPDiagnosticSessionViewController.m`. `-sessionBitmapContextWillChange:` now forces `[_session setToolbarVisible:NO]; [self showSessionToolbar:NO]` unconditionally instead of reading the dead `ui.hide_tool_bar` default, and the vendored 3-finger-tap gesture that used to toggle the toolbar back on (`-handleSingle3FingersTap:`) is now a no-op so it can never reappear. Mirrored byte-for-byte into `apps/ios/Modebi/RDP/Bridge/RDPSessionViewController.mm` as usual.

**Not-Desk fill-screen reclaims the space:** `-modebiViewerFrame` already treated `TOOLBAR_HEIGHT` as 0 whenever `_session_toolbar_visible` is NO, so hiding the toolbar permanently was enough on the native side with no further viewport-math change needed. On the Swift side, `ModebiViewportMetrics.swift`'s `currentViewerPixelSize()` dropped its hardcoded `sessionToolbarHeight` (44pt) subtraction -- it now measures the full safe-area-to-safe-area viewport, so `.fillScreen` requests the device's actual full-screen size instead of one `TOOLBAR_HEIGHT` short.

**Two-finger tap now also right-clicks, both input modes (Bud's explicit ask, bundled into the same round):** added `twoFingerTapRecognizer` (Mouse Compatibility, direct touch, 2 fingers/1 tap, requires the existing 2-finger-long-press scroll recognizer to fail first so a deliberate scroll never double-fires it) and `directFallbackTwoFingerTapRecognizer` (Direct Touch's single-finger-fallback path, same convention) in `RDPSessionViewController.mm`'s `-initGestureRecognizers`/`-modebiApplyInputModeGestureConfiguration`. Both just move the cursor to the tap location and send a right-click, mirroring the existing `-handleSecondaryTap:`/`-modebiHandleDirectFallbackLongPress:` pattern. **Deliberately not touched:** native RDPEI multitouch forwarding (only reachable once `ModebiLinuxApp` negotiates native touch) -- that path forwards every finger immediately and the architecture explicitly keeps it free of competing recognizers, since two fingers there might be a real two-finger gesture on the remote desktop itself (e.g. scrolling inside an app), not a right-click request.

**Verified:** `python3 -m pytest scripts/tests -q` 39/39; `python3 scripts/validate_structure.py` `VALIDATION_OK warnings=0`; `swift test` (ModebiCore) 129/129; `ModebiCore`/`ModebiUI` typecheck clean against the real iOS SDK via the linux-cross recipe (same pre-existing `NSLock` warning, nothing new); full native build via `scripts/linux-cross/assemble-modebi-app.sh` -- `Build complete!`, only the same pre-existing category/protocol-conformance warnings (plus the expected new ones for the two added category methods, same style as every other method in that private category). `xtool install` succeeded on Bud's connected iPhone. **Bud confirmed live, all four:** no grey bar anywhere and the remote desktop now extends further up; Fill Screen runs edge-to-edge with no letterbox bars; two-finger tap right-clicks in both Mouse Compatibility and Direct Touch; ordinary single-finger tap/drag (left-click, cursor move) unaffected.

## 2026-10-22 — Not-Desk RDP client scale hint (300%, confirmed working live); orientation lock confirmed NOT working, parked as a known limitation

Follow-up to the Fill Screen/orientation-lock entry directly below. Bud reported Fill Screen works (no visible bars). Added a FreeRDP client-side DPI hint (`FreeRDP_DesktopScaleFactor`/`DeviceScaleFactor` in `ios_freerdp.mm`'s `ios_pre_connect`, and `DISPLAY_CONTROL_MONITOR_LAYOUT.DesktopScaleFactor`/`DeviceScaleFactor` in `ios_send_monitor_layout`), for `phone_display_enabled` sessions only -- ordinary Desktop RDP keeps scale 100, unchanged. Bud explicitly chose this over the other "375%" meaning in this codebase -- the separate, much riskier host-side Mutter logical-monitor scale (`host/modebid/src/geometry.rs`'s `GeometryService`, still parked behind `MODEBID_PHONE_GEOMETRY=apply`, never live-tested, tied to a prior GNOME Shell crash history) -- after an explicit two-option tradeoff comparison. First try was 375%, confirmed live by Bud to actually take effect; called "overkill" and dialed down to **300%**, which is what's shipped now. The old hardcoded-100 comment here was stale: it was written for a "halve the requested pixel buffer" design that no longer exists (replaced by `NotDeskPortraitPreset`'s retained fixed dimensions), so there's nothing left for a real DPI hint to compound with; comment rewritten to explain the current architecture instead. `ios_freerdp.mm` isn't part of the Xcode-target mirror set at all (confirmed via `test_native_bridge_mirrors_modified_sources`'s file list) -- the Xcode target links an external, unpatched FreeRDP, so no mirror copy exists to update.

**Orientation lock: confirmed live NOT to work, root cause unknown, parked by Bud's explicit call ("it's ok").** Reviewed the code thoroughly: the `-supportedInterfaceOrientations` override is correctly placed in the main `@implementation RDPSessionViewController` block (not shadowed by the later `(Private)` category or by the `ModebiFreeRDPDiagnosticSessionViewController` subclass, which overrides no orientation method), and the installed binary was confirmed freshly rebuilt each time (the "category is implementing a method..." warnings for this exact file appeared in every build log touching it). Hypothesized a stale background process after the first reinstall and asked Bud to fully quit/relaunch; a second full rebuild+reinstall (for the scale change) gave the same chance to clear any stale process, and Bud confirmed rotation **still** works during a Not-Desk session. So the stale-process theory is now ruled out too, and the true root cause is still unknown -- this is textbook-correct iOS 16+ API usage (`-supportedInterfaceOrientations` + `UIModalPresentationFullScreen` + `setNeedsUpdateOfSupportedInterfaceOrientations`) that just isn't taking effect in this app for a reason not yet found. Left the override in place (harmless, might start working if the real cause turns out to be something external like an iOS version quirk) but added a `KNOWN LIMITATION` comment directly above it in `RDPSessionViewController.mm` so a future reader doesn't assume it's verified working. Not pursuing further for now per Bud's explicit instruction; if revisited, the next step would be adding temporary `NSLog` instrumentation inside `-supportedInterfaceOrientations` itself to confirm whether it's even being called with the expected mask at the moment of a physical rotation, rather than more static code review.

Verified this round: `test_track_c_bridge.py` **14/14** (new `test_not_desk_requests_300_percent_rdp_client_scale`, confirmed RED against 375 before the sed, GREEN after); full `pytest scripts/tests -q` **39/39**; `validate_structure.py` clean; `git diff --check` clean; full native build via `assemble-modebi-app.sh` (only the changed file's step reran); reinstalled via `xtool install` to Bud's connected iPhone both times (375 then 300).

New structural test (`test_not_desk_requests_375_percent_rdp_client_scale`, confirmed RED before the edit, GREEN after) brings `test_track_c_bridge.py` to **14/14**; full `pytest scripts/tests -q` **39/39**; `validate_structure.py` clean; `git diff --check` clean; full native build via `assemble-modebi-app.sh` succeeded (only 5 steps rebuilt, just the changed file); reinstalled via `xtool install` to Bud's connected iPhone -- this reinstall should also resolve the suspected stale-process rotation issue as a side effect, but that still needs Bud's live confirmation.

## 2026-10-22 — Not-Desk "Fill screen" preset + portrait orientation lock: implemented, built, installed, on-device check still needed

Follow-up to the Not-Desk portrait-preset entry below, from live use: Bud looked at a Balanced-preset (720×1560) session and found the desktop doesn't exactly fill the phone's viewport (expected -- `RDPSessionViewController`'s `-fitSessionViewToViewport` is aspect-preserving `MIN(viewportW/remoteW, viewportH/remoteH)` fit, so any mismatch between the requested framebuffer's ratio and the actual device viewport produces bars). Asked for (1) dimensions that would fill the screen, (2) a feature that detects/suggests fill-screen dimensions, (3) orientation locked to portrait during a Not-Desk session only.

**New `.fillScreen` preset (`NotDeskPortraitPreset.swift`):** resolves live at connect time via the EXISTING `ModebiViewportMetrics.currentViewerPixelSize()` (`ModebiUI/App/ModebiViewportMetrics.swift`) -- the same mechanism ordinary Desktop RDP already uses for adaptive sizing, now also wired into Not-Desk for the first time. No new persisted `HostProfile` fields: `notDeskRequestSize(for:connectingHost:liveViewerPixelSize:)` gained a defaulted `liveViewerPixelSize` param, only consulted for `.fillScreen`, validated by a shared `isValidPortraitRequest` (portrait, even, 200...4096 -- same bounds the native bridge already enforces independently) before use; falls back to `.defaultPreset` (Balanced) on `nil`, landscape (e.g. Setup/pre-connect screens aren't orientation-locked, so a landscape-held phone can genuinely produce a landscape live reading), or out-of-bounds input -- never silently keeps an invalid value. `.fillScreen`'s own static `width`/`height` are Balanced's numbers, documented as fallback-only. `ModebiAppState` gained `notDeskRequestedPixelSize` (shared by `launchSession` and Setup's preview label, so the label isn't stale/wrong for `.fillScreen`). The segmented Picker picks up the 4th option automatically via `NotDeskPortraitPreset.allCases`. 7 new Core tests (live size used/missing/landscape/out-of-bounds, non-fillScreen presets ignore live size, JSON round-trip) -- `swift test` **129/129**. No native-bridge change needed for sizing: traced the full call chain (`launchSession` → `FreeRDPBookmarkDraft` → `ModebiFreeRDPLauncher.m`'s `setModebiRequestedPhoneDisplaySize:` → the already-validated native setter from the prior entry) and confirmed it already carries any Swift-resolved size through unchanged.

**Orientation lock (`RDPSessionViewController.mm`, mirrored byte-for-byte as usual):** replaced the sole, vestigial `shouldAutorotateToInterfaceOrientation:` override (unconditional `YES`, the only orientation hook anywhere in either app -- no `AppDelegate`/`SceneDelegate` exists, both targets are pure SwiftUI `App` lifecycle) with the modern `-supportedInterfaceOrientations`: `UIInterfaceOrientationMaskPortrait` while `_modebiPhoneDisplayEnabled`, else `UIInterfaceOrientationMaskAllButUpsideDown` (= today's actual Info.plist-declared mask for ordinary Desktop RDP, unchanged). `_modebiPhoneDisplayEnabled` is already final by the time this is queried (set by the launcher before the presenting `UINavigationController` is even allocated), so no new state; added a defensive `setNeedsUpdateOfSupportedInterfaceOrientations` call in `-viewDidLoad` per Apple's documented pattern. Scoped to the native session VC's own presentation lifetime only -- the pre-connect SwiftUI `ConnectionFlow` screens still rotate freely, and the lock releases automatically on dismissal (no other override exists anywhere else). New structural test in `test_track_c_bridge.py` (old method gone, new method present and references `_modebiPhoneDisplayEnabled`/both masks) -- `pytest scripts/tests -q` **38/38**.

**Verified, all green:** `swift test` from `ModebiCore` (129/129); `pytest scripts/tests -q` (38/38, 8 new across both files); `validate_structure.py` (`VALIDATION_OK warnings=0`); `git diff --check` clean; `ModebiCore`/`ModebiUI` typecheck against the real iOS SDK via the linux-cross recipe (same single pre-existing `NSLock` warning as always, nothing new); full native build via `assemble-modebi-app.sh` (only the same pre-existing category/protocol warnings); `xtool install` to Bud's connected iPhone succeeded.

**Not done -- needs Bud on the actual phone:** whether the 4 segmented-control titles ("Classic · 9:16", "Balanced · 9:19.5", "Tall · 9:20", "Fill screen") truncate (no existing precedent for a 4-item segmented control in this codebase -- the only other one has 2), whether Fill Screen actually fills the viewport edge-to-edge with no visible bars, whether the device genuinely refuses to rotate during a Not-Desk session while an ordinary Desktop RDP session still rotates normally, and the real negotiated size GRD returns for a Fill-Screen request (same "a request is not proof the host accepted it" caveat as every other preset).

## 2026-10-22 — Not-Desk portrait presets implemented per `docs/not-desk-portrait-presets.md`: all 4 code tasks done, Task 5 (live device) blocked on phone being connected

Implemented all four code tasks from the plan Bud wrote for Hermes
(`docs/not-desk-portrait-presets.md`), TDD throughout. Not-Desk now requests
one of three saved-per-host portrait aspect ratios instead of the old
hard-coded fixed landscape `3840x2160` -- a request, not a guarantee the
host accepts it; nothing here touches ordinary Desktop RDP sizing, GNOME
display config, or the physical HDMI monitor.

**Task 1 (`ModebiCore`):** new `NotDeskPortraitPreset` enum --
`.classic`/`.balanced`/`.tall` map to `(720,1280)`/`(720,1560)`/`(720,1600)`,
`.defaultPreset = .balanced`. New optional `HostProfile.notDeskPortraitPreset`
field, nil-safe for legacy saved profiles, fully independent of
`preferredWidth`/`preferredHeight` (ordinary Desktop's own fields, untouched).
Also added a pure resolver, `NotDeskPortraitPreset.notDeskRequestSize(for:connectingHost:)`,
that falls back to `.defaultPreset` whenever the passed `HostProfile` doesn't
actually match the connecting host (by `host` or `tailscaleHost`) -- the
guard against a stale/different host's saved preset leaking into another
profile's request that Task 3 needed. New
`NotDeskPortraitPresetTests.swift`, 10 cases (pixel mapping, portrait/even/
200...4096 bounds, legacy-JSON decode, round-trip, resolver match/mismatch/
nil/Tailscale-fallback cases) -- all green, plus the full existing Core
suite (122/122).

**Task 2 (`ModebiUI`):** `ModebiAppState.notDeskPortraitPreset` (read) and
`setNotDeskPortraitPreset(_:) throws` (write) added right next to the
existing `phoneDisplayEnabled`/`setPhoneDisplayEnabled` pair, same
copy-then-`persist(updating:asActive:)`-then-assign pattern. `SetupScreen`
gained a segmented `Picker("Not-Desk display shape", ...)` directly below
the Not-Desk toggle, visible only when `phoneDisplayAvailable`, showing the
live `width×height` and a one-line next-session/rotation explainer; save
errors route through the existing `displaySaveError` state. Not visually
inspected on a real device yet (no simulator/Xcode in this sandbox) --
worth a glance for segmented-control label truncation on first live test.

**Task 3 (`ModebiUI`):** `ModebiAppState.launchSession` no longer zeroes
`target.preferredWidth/Height` for phone mode to force the native bridge's
adaptive sizing; it now calls the Task 1 resolver with `hostProfile` and
`profile.host` and assigns the resolved pixels directly. Ordinary Desktop
(`phone == false`) path is unchanged.

**Task 4 (native bridge, mirrored byte-for-byte across both
`ModebiLinuxApp`/Xcode-target copies, confirmed via `diff` before and after):**
- `RDPSessionViewController.h`/`.mm`: new `modebiRequestedPhoneDisplaySize`
  property, manually validated in its setter (even, portrait, `200...4096`
  per side; anything invalid silently falls back to `(720,1560)` rather than
  the old `3840x2160`) and initialized to that same safe default in `-init`
  so a session never starts from `CGSizeZero`. `-modebiPhonePixelsForViewSize:`
  now ignores its `viewSize` argument entirely and returns the retained
  `_modebiRequestedPhoneDisplaySize` -- captured once, reused unchanged by
  both `-sizeForFitScreenForSession:` (initial connect) and every later
  `-modebiRequestPhoneDisplaySize:` (DISP rotation request), deliberately
  *not* re-read from the session's own mutable, server-renegotiable FreeRDP
  settings post-connect, so a rotation can never accidentally re-send a
  different size than what the user picked in Setup.
- `ModebiFreeRDPLauncher.m`: removed the old
  `freerdp_settings_set_uint32(..., FreeRDP_Desktop{Width,Height}, 0)`
  phone-mode override entirely -- `width`/`height` (now the resolved preset
  pixels from Task 3) flow straight into the FreeRDP settings like every
  other connection. Added one line setting
  `sessionViewController.modebiRequestedPhoneDisplaySize` from those same
  `width`/`height` right after `setModebiPhoneDisplayEnabled:`.
- 6 new structural tests in `scripts/tests/test_track_c_bridge.py`: no
  `3840`/`2160` left anywhere in the controller, the pixels method and the
  new setter both actually reference `_modebiRequestedPhoneDisplaySize`/
  bounds-check it, the launcher no longer zeroes the FreeRDP dimensions and
  does call the new setter. Watched these fail first against the
  unmodified source (RED), then pass after the edits (GREEN).

**Verification, all green:** `swift test` from `ModebiCore` (122/122,
including the 10 new cases); `/usr/bin/python3 -m pytest scripts/tests -q`
(37 passed, including the 12 in `test_track_c_bridge.py`, 6 new);
`python3 scripts/validate_structure.py` (`VALIDATION_OK warnings=0`); `git
diff --check` clean. Typechecked both `ModebiCore` and `ModebiUI` against
the real iOS SDK via the `scripts/linux-cross/README.md` quick-path recipe
(`swift build --build-system swiftbuild --triple arm64-apple-ios ...`) --
both compile clean (`ModebiUI` has one pre-existing, unrelated `NSLock`
warning, nothing from this change). Then built the **entire app**,
Objective-C++ bridge included, with
`scripts/linux-cross/assemble-modebi-app.sh` (`MODEBI_FREERDP_LINUX_ROOT`
already pointed at the existing `~/freerdp-ios-spike-linux/FreeRDP`
checkout) -- `Build complete!`, only the same pre-existing
category/protocol-conformance warnings this file has always produced, app
assembled to `apps/ios/ModebiLinuxApp/xtool/ModebiLinuxApp.app`, ready for
`xtool install`.

**Not done -- Task 5 of the plan, blocked on the physical device:**
`xtool devices` hung with no device attached (same already-documented
sandbox behavior as the 2026-10-20 entry below, not a new bug). No
`xtool install`, no live session, no on-device read of the *actual
negotiated* `Fixed W×H` overlay for any of the three presets, no
`probe-display-topology.py` run while connected, no per-host persistence or
rotation check on real hardware, no Desktop-mode regression check live.
**Next, once the iPhone is connected:** `xtool install
apps/ios/ModebiLinuxApp/xtool/ModebiLinuxApp.app`, then work through the
plan's Task 5 acceptance script exactly as written -- all three presets,
read the real negotiated overlay (not just what was requested), confirm
`Meta-0` stays distinct from `HDMI-2` and `HDMI-2`'s own geometry is
unchanged throughout, test rotation/reconnect/per-host persistence, and
confirm ordinary Desktop-mode is unaffected. If GRD overrides any portrait
request, stop and record requested-vs-actual rather than shipping a
misleading claim (plan's explicit failure policy).

## 2026-10-21 — App Store release workflow (`.github/workflows/release-app-store.yml`): two failures fixed, not yet green

Branch: `claude/github-workflow-failure-wimbsh`. Its first commit (`0236439`) was merged to `main` as PR #4. The second commit (`2decc1d`) is pushed to the branch but **not merged and has no PR yet**. It's a manual `workflow_dispatch` job on `macos-15`; nothing triggers it automatically.

**Run #2 (`39497966661`, `7cd2ed9`):** the job never got a runner (`runner_id: 0`, no logs) and was cancelled ~15 min after queueing. Nothing in the repo caused it. The likely cause was Actions billing or spending limit on this private repo (macOS minutes bill at 10×); it went away by run #3 without any repo change. While reading the workflow, I found a real bug: the "Fetch vendored FreeRDP tree" step asserted `FreeRDP-task02-bounded`. The `freerdp-ios-frameworks-v1` release zip extracts to `FreeRDP-task02-makefiles/{build,client}` (checked by downloading the asset), which matches `apps/ios/project.yml`. Fixed in `0236439`, which also added `timeout-minutes: 60` and dropped the stale "will 404 until the release exists" comment.

**Run #3 (`39502303541`, `52445fb`):** Checkout, XcodeGen, the FreeRDP fetch and `xcodegen generate` all passed. It then failed in "Write App Store Connect API key to a temp file" with `base64: stdin: (null): error decoding base64 input stream`, so the `ASC_API_KEY_P8_BASE64` secret's value is not clean base64. That probably means the raw `.p8` PEM was pasted in, or the value has wrapped lines or CRLF. Fixed in `2decc1d`:
- The secret is now passed via `env:` instead of being inlined into the script.
- The step accepts either the raw PEM or base64; whitespace and CR are stripped before decoding.
- It errors out clearly if `ASC_API_KEY_ID`, `ASC_API_ISSUER_ID` or the key secret is empty, or if the result has no `BEGIN PRIVATE KEY` header.

I tested the extracted step script locally on Linux with a throwaway EC key in each form. Raw PEM, single-line base64 and 40-col CRLF-wrapped base64 all wrote a byte-identical key. Garbage, non-key base64 and empty each exit 1 with the intended message. `python3 scripts/test_certificate_bridge.py` passes.

**Run #4 (`39505602462`, same branch, 2026-10-20 22:06):** re-dispatched before the secret was fixed on GitHub; failed at the same base64 step as run #3, confirming the repo-side fix was correct and the remaining problem was purely the secret's stored value.

**Run #5 (`39529748329`, same branch, 2026-10-21 01:52):** Bud moved the `.p8` to `/home/bud/.yeyo/apple/AuthKey_32XA25KYMQ.p8` locally; I base64'd it and set `ASC_API_KEY_P8_BASE64` via `gh secret set` (value never printed/logged). That step now passes, and **Archive passes** too — first time this job has gotten that far. It failed one step later, in **Export IPA**:
```
error: exportArchive Cloud signing permission error
error: exportArchive No signing certificate "iOS Distribution" found
error: exportArchive No profiles for 'systems.paperweight.modebi' were found
```
`apps/ios/Modebi/ExportOptions.plist` is correctly configured for automatic cloud signing (`method: app-store-connect`, `teamID: 6PA43G2WVX`, `signingStyle: automatic`), so this isn't a repo bug. The ASC API key (`ASC_API_KEY_ID` = `32XA25KYMQ`) most likely lacked **Access to Certificates, Identifiers & Profiles**, which requires the key's role to be Admin or App Manager — narrower roles (e.g. Developer) can't drive Xcode Cloud-managed signing. This is set once at key creation and can't be changed after.

**Run #6 (`39530854105`, same branch, 2026-10-21 02:03):** Bud generated a new admin-role key, `GAUWTB7BMV`, at `/home/bud/.yeyo/apple/AuthKey_GAUWTB7BMV.p8`. I set `ASC_API_KEY_ID` and re-base64'd `ASC_API_KEY_P8_BASE64` for it. **Archive and Export IPA both passed** — confirms the new key has the right role. Failed one step later, in **Upload to App Store Connect**:
```
altool: option '-' is unknown: ignored
Unable to upload archive. Failed to authenticate ... Failed to load AuthKey file ... could not be found in any of these locations:
'~/work/modebi/modebi/apps/ios/private_keys', '~/private_keys', '~/.private_keys', '~/.appstoreconnect/private_keys'
```
Real, pre-existing workflow bug, unrelated to secrets: unlike `xcodebuild`, `xcrun altool --upload-app` has **no `--private-key` flag** — the one in the workflow was silently ignored, and altool only auto-discovers `AuthKey_<ID>.p8` in a fixed list of directories. Fixed in `5dbbbea`: the "Write App Store Connect API key to a temp file" step now also copies the key into `~/.appstoreconnect/private_keys/AuthKey_<ID>.p8` (mode 600), and the bogus `--private-key` flag is dropped from the altool invocation. Validated the updated step script locally on Linux with a throwaway key and a fake `$HOME` — both the `xcodebuild` path and the new altool path end up byte-identical to the source key, correct permissions. `python3 scripts/test_certificate_bridge.py` passes.

**Run #7 (`39531173486`, same branch, 2026-10-21 02:06):** Archive and Export IPA still pass; Upload got **past authentication** this time (confirms the altool fix worked) and failed on a new, unrelated error:
```
No suitable application records were found. Verify your bundle identifier "systems.paperweight.modebi" is correct and that you are signed in with an Apple ID that has access to the app in App Store Connect. (-19000)
```
`apps/ios/project.yml` confirms the bundle ID is exactly `systems.paperweight.modebi` (not a typo in the repo). This means **no App record exists yet in App Store Connect** for that bundle ID under team `6PA43G2WVX`, or the `GAUWTB7BMV` key doesn't have access to it. Bud created/fixed the App Store Connect app record between this run and the next.

**Run #8 (`39532601034`, same branch, 2026-10-21 02:21):** app record problem resolved; Archive/Export IPA/auth all pass. Upload failed on a new, final-infrastructure error:
```
Validation failed (409) SDK version issue. This app was built with the iOS 18.5 SDK. All iOS and iPadOS apps
must be built with the iOS 26 SDK or later, included in Xcode 26 or later, in order to be uploaded to App
Store Connect or submitted for distribution.
```
`runs-on: macos-15` only has Xcode 16.4 (iOS 18.5 SDK). Confirmed via web search that `macos-26` has been GA on GitHub-hosted runners since 2026-02-26 and defaults to Xcode 26.6 (iOS 26 SDK). Fixed in `69a466b`: bumped `runs-on` to `macos-26`.

**Run #9 (`39532894470`, same branch, 2026-10-21 02:25): ALL GREEN.** Every step passed — Checkout, XcodeGen, FreeRDP fetch, Generate Xcode project, write API key, Archive, Export IPA, and **Upload to App Store Connect**. This is the first fully successful run of this workflow. The build is now in App Store Connect processing (TestFlight/App Review from here is outside CI).

**Branch `claude/github-workflow-failure-wimbsh` now has 5 commits beyond main's last merge of it:** `0236439` (merged via PR #4), then `2decc1d`, `fbbc465`, `6a80360`, `5dbbbea`, `4787964`, `69a466b` — not yet merged to `main`. **Open a PR and merge it** so the next manual dispatch from `main` is the known-good config; don't re-derive these fixes from scratch next time.

**If this regresses:** the fixes layered in order were (1) correct FreeRDP release folder name, (2) accept raw-or-base64 `.p8` + validate secrets, (3) give the ASC API key Admin/App Manager role in App Store Connect (not a repo change), (4) copy the key into `~/.appstoreconnect/private_keys` for `altool` (it has no `--private-key` flag), (5) create the App Store Connect app record for `systems.paperweight.modebi` (not a repo change), (6) bump to `macos-26` for the iOS 26 SDK requirement. Any future SDK-version bump from Apple will likely need another `runs-on` bump the same way.
5. CI warns that `actions/checkout@v4` and `actions/upload-artifact@v4` target the deprecated Node 20. This is harmless for now; bump them when convenient.

## 2026-10-20 — Fixed Phone Display geometry (3840x2160 @ 375% scale): implemented, staged, not yet live-tested

Picks up the "Parked, not implemented" exact-resolution/scale feature from the 2026-10-19 entry below, now simplified to a straight landscape 16:9 config (no Portrait Right rotation) since the dock-on-extend fix already lands the dock on the virtual monitor without needing mirror mode. Before writing any code, checked whether the prior `ApplyMonitorsConfig` crash (`signal 11`, 2026-10-20 02:23:05) matches a known, patchable Mutter bug: it doesn't. The closest match, Launchpad #2148655 (SIGSEGV in `meta_logical_monitor_get_layout` on duplicate-EDID monitor hotplug), is a different trigger and is already fixed in potna's installed `mutter 50.1-0ubuntu2.2` (fix landed in `50.1-0ubuntu2.1`). The likely cause remains a malformed hand-rolled D-Bus payload, not an upstream defect — consistent with `docs/phone-display-geometry-investigation.md`'s own conclusion to use `gdctl` with `--verify` first.

**iOS side (one function):** `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/RDPSessionViewController.mm`'s `-modebiPhonePixelsForViewSize:` now unconditionally returns `CGSizeMake(3840, 2160)` for Phone Display mode instead of the adaptive half-device-pixel size. `DesktopScaleFactor`/`DeviceScaleFactor` stay at 100 in `ios_freerdp.mm` (untouched) — the 375% scale is a separate, host-side Mutter axis. Mirrored byte-for-byte to `apps/ios/Modebi/RDP/Bridge/RDPSessionViewController.mm` (enforced by `scripts/tests/test_track_c_bridge.py`).

**Host side (new, isolated module):** `host/modebid/src/geometry.rs` — a `GeometryService`/`GeometryBackend` pair, decoupled from `display.rs`'s existing ownership/restore logic entirely. Discovery shells out to the already-existing, already-tested `scripts/ubuntu/probe-display-topology.py` (now packaged to `/usr/share/modebi/probe-display-topology.py`) and parses its JSON — never `gdctl show`'s text tree. Identifies the virtual Phone Display connector as whatever's new relative to a baseline captured at phone-mode activation (aborts on ambiguity or a vanished physical connector). Three pre-flight gates run in pure Rust before any subprocess call: the virtual monitor must have actually negotiated `(3840, 2160)` pixels, must advertise `3.75` as a supported scale (the investigation doc recorded a live virtual output previously advertising only `1.0` — a legitimate abort outcome, not a bug), and a defense-in-depth re-check that every physical-monitor request still matches its own just-read fields verbatim. Mutation always goes through `gdctl set --verify` first; only on success does it repeat the exact same argv without `--verify` — never `--persistent`, never a retry, never a fallback value. The Mutter transform-enum-to-`gdctl`-string mapping was verified by reading `/usr/bin/gdctl`'s own `Transform.enum_names()` source directly (`ROTATE_270_FLIPPED`=6→`"flipped-270"`, `ROTATE_180_FLIPPED`=7→`"flipped-180"` — genuinely swapped from naive numeric-order guessing, exactly the mismap risk worth checking rather than assuming).

Triggered from `lib.rs`'s `set_display_mode` handler via a bounded `tokio::spawn` (750ms poll, 20s give-up) after a successful `enable_phone_mode()` — never blocks the POST response (covered by a dedicated integration test using a deliberately slow fake backend). Gated behind `MODEBID_PHONE_GEOMETRY` (`off`/`verify-only`/`apply`, unrecognized or unset ⇒ `off`, documented in `host/packaging/debian/modebid.env`, **ships off**). Every attempt appends a durable, synced line to `$XDG_STATE_HOME/modebi/geometry-apply.log` before and after each `gdctl` call — readable without `journalctl` after a crash ejects the session to GDM. No restore/revert logic in this version: the applied scale lives on Mutter's in-memory logical-monitor object for that connector instance, which should cease to exist once GRD drops the virtual monitor on disconnect; this is **not yet proven empirically** and is the first thing to check live (see below).

**Verified locally, all green:** `cargo test -p modebid --offline` (new `geometry.rs` unit tests: transform table round-trips all 8 values against the just-read `gdctl` mapping, `build_requests` passthrough/rejection cases, `gdctl_args` full-float-precision formatting; new `tests/geometry.rs`: happy path verify-then-apply, verify failure aborts before any real apply, unsupported-scale/mismatched-resolution/ambiguous-connectors/vanished-physical-connector all abort with zero `gdctl` calls, poll timeout returns cleanly, off-mode never probes, and the non-blocking HTTP integration test — plus the full pre-existing suite, 54 tests total across all binaries, unaffected). `cargo fmt --all -- --check` clean after one auto-format pass. `/usr/bin/python3 -m pytest scripts/tests -q`: **27 passed** (extended the existing `.deb`-contents test to assert the probe script is packaged). `python3 scripts/validate_structure.py`: **VALIDATION_OK warnings=0**. `git diff --check` clean. `swift test` (ModebiCore): **110 passed**, unaffected (no Swift touched). `xtool dev build` and the full `scripts/linux-cross/assemble-modebi-app.sh` both succeeded against the real iOS SDK — only pre-existing, unrelated category/protocol warnings, same as every prior entry touching this file.

**Not done:** `xtool devices`/`xtool install` to Bud's physical iPhone — `xtool devices` hung in this session (matches this repo's own already-documented hanging behavior for that command; not a new finding, not retried). The assembled `.app` at `apps/ios/ModebiLinuxApp/xtool/ModebiLinuxApp.app` is ready for `xtool install` once Bud has the device attached. **No live test on potna at all**: the required order per `docs/phone-display-geometry-investigation.md` is `MODEBID_PHONE_GEOMETRY=verify-only` first, a full connect/verify-log/disconnect cycle confirming `HDMI-2` stays byte-identical throughout, *then* `apply` — do not skip straight to `apply`. If the live virtual monitor doesn't advertise `3.75` as a supported scale (as the 2026-10-20 investigation's one live sample showed), the safe fallback is to ship the iOS resolution fix alone and drop the scale half of this feature.

## 2026-10-20 — GNOMAD-owned dock preference (source + package staged; not installed)

Bud confirmed: after the dock appeared on extended `Meta-0`, a **fresh** Files launch from that phone dock still appeared on physical primary; GNOME `Super+Shift+Right` moved it to the phone successfully. Window placement is a separate problem; do not claim the dock preference fixes it, nor promote the virtual output to primary without a distinct safety gate.

Implemented Ubuntu Dock lifecycle in `host/modebid/src/display.rs`: when an authenticated Phone Display activation transitions GRD from mirror to extend, check whether `org.gnome.shell.extensions.dash-to-dock` has `multi-monitor`; if it was false, durably record ownership in the existing display restore record and set true. On mirror restore/crash recovery, put it back to false **only if GNOMAD owned the change and it is still true**. If already true, Dock absent, already extended, or restore file from old binary, don't take ownership or reset it. Never touches DisplayConfig or physical monitor geometry. Added fake-backend tests for normal/restore, already-enabled, absent Dock, old record, recovery and intervening user false. The legacy restore record `{"previous":"mirror-primary"}` currently on potna lacks dock ownership, so future install will **not** undo Bud's existing manually enabled `true`. Existing installed daemon remains unchanged until install/restart.

TDD: focused test first failed with missing trait method; after implementation `/home/bud/.cargo/bin/cargo test -p modebid --offline` green (including 14 display integration tests), `cargo fmt --all -- --check` clean. From repository root `/usr/bin/python3 -m pytest scripts/tests -q`: **24 passed**; `python3 scripts/validate_structure.py`: **VALIDATION_OK warnings=0**; `git diff --check` clean. Staged but **did not install** package at `/home/bud/modebi-host-dock-preview_0.1.0_amd64.deb` using `scripts/ubuntu/setup-test-host.sh --stage-only`; verified packaged binary hash matches `host/target/release/modebid` and contains Ubuntu Dock schema. Do not restart/install while Bud's phone session is active; after a safe disconnect, Bud can decide when to install the staged package and run a fresh mirror→phone→mirror lifecycle check. No live proof yet that new binary toggles/restores on device; current live dock is the manual setting.

## 2026-10-20 — live extended session: dock fixed, window placement unresolved

Bud paired and connected in Phone Display (`extend`). Read-only DisplayConfig captured virtual `Meta-0` at 584×1144@60, scale 1.0 only, non-primary, to the right of physical `HDMI-2` (primary). With Bud's permission, changed **only** `org.gnome.shell.extensions.dash-to-dock multi-monitor` from `false` to `true`; readback confirmed, and Bud confirmed the dock now appears on the phone. Do not revert that successful preference absent Bud's request. No `ApplyMonitorsConfig` call or primary switch. Bud then reported Files and other opened windows still appearing on the physical primary; the old plan's claim that new windows follow the phone pointer was incorrect/unverified and has been corrected in `docs/2026-10-17_000000-modebi-phone-display-mode-plan.md`. Host companion uses `gtk-launch` without any monitor placement parameter. GNOME's configured move-right shortcut is `<Super><Shift>Right`; phone virtual monitor is right of HDMI. Bud confirmed this shortcut moved a fresh Files window from the primary onto the phone; Files was not already open before the phone-dock launch. Thus the next fix is initial placement of *new* windows, as prioritized at the top of this handoff. Do not promote phone to primary or change display modes without separate consent and recovery gate. The successful dock change does not resolve window placement or exact-resolution/scale feature.

## 2026-10-20 — phone-display geometry: read-only investigation, no live mutation

Continued the parked exact-resolution/orientation/dock issue; details and stop gates in `docs/phone-display-geometry-investigation.md`. The previous compositor crash is corroborated by a GNOME Shell journal entry (`signal 11`, 02:23:05 -05:00), but the exact failing D-Bus field is unknown. Current read-only topology: only physical `HDMI-2`, 3840×2160@30, scale ~2.6667, primary; GRD currently `mirror-primary`, so **no virtual output was available to inspect**. Installed GNOME `gdctl` provides a structured DisplayConfig client, but even `set --verify` calls the live compositor: do not try it on the physical session without an explicit recovery/opt-in gate. Ubuntu Dock's existing `multi-monitor=false` and primary-targeting preference make a dock-only experiment a safer first hypothesis than promoting the RDP virtual monitor to primary; neither was tested or changed. Primary selection would not itself fix framebuffer size/orientation.

Added `scripts/ubuntu/probe-display-topology.py`: read-only, 5s `GetCurrentState` inventory of physical modes/scales and logical primary/transform; requires `/usr/bin/python3` (the Hermes venv lacks `gi`). Offline synthetic mirror/extend tests added in `scripts/tests/test_display_topology_probe.py`. Executed: `/usr/bin/python3 scripts/ubuntu/probe-display-topology.py` succeeded against the current real mirror topology; `/usr/bin/python3 -m pytest scripts/tests -q` **24 passed**; `python3 scripts/validate_structure.py` **VALIDATION_OK warnings=0**; `git diff --check` clean. No iPhone build/install or live extended-session validation; no host display setting or binary changed. Next: while Bud voluntarily uses the already-installed Phone Display option, collect the probe's read-only **extended-session** topology, dock screenshot, and settled phone bitmap; then discuss a dock-only change with rollback before considering virtual-primary. Exact portrait resolution/scale/rotation remains parked behind explicit live-mutation consent and a local recovery plan.

## 2026-10-20 — GNOMAD off-WiFi connectivity + phone-display mode: five real bugs fixed, one feature parked

Direct continuation of the 2026-10-19 Liquid Glass/Tailscale-fallback work
below, picking up Bud's live on-device reports against the installed build.
Everything in this entry was verified live via `xtool install` to Bud's
iPhone and real `modebid`/GRD state on potna, not just structurally.

**Tailscale MagicDNS trust (`FreeRDPBookmarkDraft.swift`):** connecting via
the Tailscale MagicDNS hostname (`potna.tail88a859.ts.net`) was refused by
the local/VPN-scope gate -- `isLocalNetworkOnly` already trusted `.local`
mDNS names and raw Tailscale CGNAT IPs (`100.64.0.0/10`) but had no branch
for `.ts.net` suffixes. Added one, matching the `.local` pattern. Covered by
a new `HostScopeTests` case.

**Bare-hostname trust via companion pairing (`FreeRDPAdapter.swift`,
`RDPModels.swift`, `ModebiAppState.swift`):** Bud's actual LAN hostname
(`potna`, no suffix) still failed the same gate -- it's neither an IP nor a
recognized suffix. Rather than keep special-casing hostname shapes, added
`RDPConnectionProfile.isTrustedViaPairing`, set from
`companionCoordinator.isPaired` for the exact profile being connected to
(verified this is safely per-profile-scoped: the Keychain token store keys
by `profile.id`, and `selectProfile`/`restoreSavedPairing` refresh `isPaired`
for that exact profile right before `runConnection` builds the RDP profile
-- no cross-host trust-leak risk). `FreeRDPAdapter.connect()`'s gate now
accepts `isLocalNetworkOnly || isTrustedViaPairing`. Two new
`RDPClientContractTests` cases (reject un-paired non-local host, accept a
paired one).

**Port 3389 (GDM Remote Login): investigated at length, confirmed not
client-fixable, left alone.** Added a defensive native fix
(`ios_freerdp.mm`'s `ios_on_redirect`, rewrites a redirect's `ServerHostname`
back to the real host if GDM ever points it at loopback) since it's a safe
no-op otherwise -- but live host-journal evidence across repeated attempts
showed two *different* real failure modes, neither of them the loopback
case: a TLS/NEGO handshake failure before any redirect logic even runs, and
(on attempts that get further) `Failed to peek routing token: Cancelled` --
GDM's own routing-token resolution failing server-side, which
`libfreerdp`'s client-side redirect handling explicitly cannot work around
(it skips hostname rewriting entirely when a routing token is present).
Conclusion: 3389 is a `gnome-remote-desktop`/GDM-side limitation, not a
GNOMAD bug. Port 3390 (Desktop Sharing) remains the supported path and
already covers the real use case (mobile access to an already-logged-in
session).

**Phone-display mode: two real bugs found via live host-side monitoring,
not guessing.** Live-watched `gsettings get
org.gnome.desktop.remote-desktop.rdp screen-share-mode` + `ss` connection
state during real connection attempts (not log reading after the fact) to
catch what was actually happening in real time:
- `CompanionCoordinator.prepareDisplay` polls `GET /v1/display/mode` after
  requesting phone mode, waiting for `status == "ready"` -- a value the host
  *never sends* (confirmed directly via the real API: `status` is only ever
  the same `"supported"`/`"unsupported"` capability flag `/v1/capabilities`
  reports, with readiness actually expressed by the separate `mode` field
  catching up to what was requested). The mode switch was succeeding
  almost instantly every time, but the client could never recognize
  success, exhausted its poll budget, and ran its "best-effort restore to
  mirror" fallback right as the RDP session launched -- exactly the "phone
  display always shows a mirror" symptom Bud reported. Fixed to check
  `result.mode == requested` instead. Two `CompanionCoordinatorTests` cases
  rewritten to the corrected contract (they'd encoded the same wrong
  `"restarting"`/`"ready"` assumption the production code had).
- Separately, `ModebiAppState.prepareDisplay`'s staleness guard compared
  the connecting `RDPConnectionProfile.host` against `hostProfile.host`
  directly -- silently skipping the whole companion call (no error, just
  falls back to normal mirrored RDP) whenever a connection actually
  resolved via the Tailscale fallback host instead of the primary one.
  Fixed to accept either `hostProfile.host` or `hostProfile.tailscaleHost`.
- Once mode-switching actually worked, Bud reported the resulting virtual
  desktop was unusable -- windows too large to see in full. Root cause:
  `ios_freerdp.mm`'s phone-display block hardcodes
  `DesktopScaleFactor`/`DeviceScaleFactor` to 200 (a DPI hint), while
  `RDPSessionViewController.mm`'s `-modebiPhonePixelsForViewSize:`
  *already* halves the requested pixel buffer as its own, separate
  bandwidth trade-off. Applying both compounds: the logical GNOME desktop
  ends up roughly a quarter of the real usable area, and GNOME windows
  (fixed logical-pixel minimums, not aware of the virtual scale) can't fit.
  Dropped both hardcoded values to 100 (in both `ios_pre_connect` and
  `ios_send_monitor_layout`) so only the intentional pixel-buffer halving
  applies. Confirmed by Bud live: "looks a lot better."

**Host-side bug, unrelated to any of the above, found and fixed along the
way:** `modebid`'s `/v1/capabilities` response was missing the `displayMode`
field entirely (confirmed directly via `curl`+a throwaway CLI pairing),
which the iOS client defaults to `"unsupported"` on a missing key -- this is
why the Phone Display toggle stayed locked even after pairing succeeded.
Root cause: the installed `/usr/bin/modebid` binary (built 2026-10-16, a
"verification install, not the packaged .deb" per its own systemd
description) predated the `displayMode`-in-capabilities work
(`eda6df1 feat(modebi): device-adaptive virtual desktop sizing`,
2026-10-17) entirely -- stale deployment, not a source bug. Also discovered
a second, independent `modebid` instance running under a dedicated
`modebi-phone` service account, bound to `127.0.0.1:8765` only, competing
for the same port once Bud's instance (the one with the public `0.0.0.0`
bind, confirmed as the one actually serving the phone all session) was
restarted -- resolved via `sudo systemctl -M modebi-phone@ --user stop
modebid.service`, then `sudo cp --remove-destination
host/target/release/modebid /usr/bin/modebid` (the `--remove-destination`
matters: a plain `cp` hits `ETXTBSY` while *any* process, owned by any
user, is executing the target inode) and restarting Bud's instance.
Verified post-fix via direct `curl`: `displayMode: "supported"` now present.

**Parked, not implemented: exact resolution/orientation for phone-display
mode.** *(Rotation part superseded 2026-11-07: opt-in "Rotate · this monitor" via `gdctl`, see the top entry.)* Bud wants phone-display mode to mirror the primary monitor (not use
GRD's separate `extend` virtual output -- the Ubuntu dock doesn't render on
`extend`) at a fixed Portrait Right / 3840x2160 / 30Hz / 375% config,
applied on connect and reverted on disconnect. Live-tested the mechanism
this would need -- Mutter's `org.gnome.Mutter.DisplayConfig` D-Bus
`GetCurrentState`/`ApplyMonitorsConfig` (confirmed potna's primary is a
real physical 55" monitor on `HDMI-2`, not virtual/headless) -- and a
single hand-built `ApplyMonitorsConfig` call **crashed gnome-shell/mutter
outright**, kicking Bud's real session back to the GDM login screen (it
auto-recovered within about a minute via what's presumably automatic
login; no apparent data loss, but not confirmed beyond "looks normal
now"). The orientation-transform value was never actually determined (the
crash happened before any visible effect). Given a single raw D-Bus call
broke the compositor on the first attempt against Bud's real, physical
monitor, this needs a safer validation path next time -- not more
hand-built `gdbus call` invocations live against production. Worth checking
whether GNOME's own settings-daemon/control-center source shows the
correct call shape before trying again, and testing against something
lower-stakes than Bud's only monitor if at all possible.

**Executed verification:** `swift test` in `apps/ios/ModebiCore` green
(110 tests, +6 new) after every change above. `xtool dev build` clean after
each change (only pre-existing, unrelated warnings). Every fix installed to
Bud's real iPhone via `assemble-modebi-app.sh` + `xtool install` and
confirmed live, except the parked Mutter work. All of the above is one
commit, `19de927`.

## 2026-10-19 — Native Xcode FreeRDP path/build reconciliation: RESOLVED

The long-standing blocker ("native-Xcode target has a pre-existing external
FreeRDP checkout dependency and may remain unbuildable until that dependency
is present," `docs/ios-device-build.md`) is fixed. `apps/ios/project.yml`'s
FreeRDP source/header/framework paths were pointed at `FreeRDP-task02-bounded`
-- a clone that was never created or built -- while a complete, already-built
clone sat at a *different* path, `FreeRDP-task02-makefiles` (built via the
Unix Makefiles CMake generator, on t640, dated 2026-10-14), discovered by
inspecting the Mac directly over SSH rather than trusting the docs' own
"not built yet" claim, which was stale. Renamed all `project.yml` path
references to the real clone and removed the `Debug-iphoneos/` segment from
the framework paths (the Makefiles generator's actual output layout has no
such subdirectory; that assumption came from the old Xcode-generator layout).

Two further build failures surfaced once the paths resolved -- both now
fixed, confirming this was genuinely the first time this target has ever
compiled this far:
- `apps/ios/Modebi/RDP/Bridge/RDPSessionViewController.h` didn't exist in the
  native target at all (only `RDPSessionViewController.mm` did); the quote
  `#import` was silently resolving to the *vendor* FreeRDP checkout's
  unmodified header instead, which doesn't declare `ModebiInputMode`/
  `ModebiTouchTransportState`. Copied the already-correct header over from
  the Linux-cross mirror (`apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/include/`),
  where it already existed and the two `.mm` files were already byte-identical.
- `scripts/t640/sync-to-t640.sh` didn't exclude `apps/ios/ModebiCore/.build/`
  or `host/target/`; permission errors reading those interrupted rsync's
  `--delete` pass before it reconciled `apps/ios/Modebi/`, leaving
  pre-refactor stale files (`Modebi/Services/`, `Modebi/Features/`,
  `Modebi/Models/`) on the Mac's `~/modebi` that no longer exist in this repo
  and caused duplicate-symbol build failures. Added the exclusions; a clean
  re-sync removed the stale files.

**Executed verification:** `xcodegen generate` and an unsigned
`xcodebuild ... CODE_SIGNING_ALLOWED=NO build` of the `Modebi` scheme both
succeeded on t640 via SSH (build launched detached with `nohup ... &` and
polled via its log file, so a flaky SSH reconnect -- observed independently
this session -- couldn't kill it). Confirmed via direct inspection over SSH
(not assumed) that all five `.framework` bundles, the patched FreeRDP source
tree, generated headers, and the two required `.xib` resources exist at the
new paths before editing `project.yml` to point at them. Not yet attempted:
the signed archive build (needs the Mac's console/GUI-unlocked keychain,
same constraint as existing codesigning steps) and an actual on-device
install/launch of this native build.

**Also observed, documented in `docs/ios-device-build.md`:** bare
`xcodebuild -version` hangs indefinitely every time over a plain SSH session
on this Hackintosh (confirmed independent of Spotlight indexing state, login
session state, and a full reboot), but completes in a couple seconds in
Terminal.app at the console. The actual build commands above ran fine over
SSH regardless; only bare interactive `xcodebuild` invocations were ever
observed to hang.
## 2026-10-19 — GNOMAD redesign spec v1.0 (docs/gnomad-redesign-spec.md)

Implemented the full spec across both UI stacks on branch `claude/gnomad-ui-redesign-sdxye3`; details and every deliberate deviation are in `docs/gnomad-redesign-implementation-notes.md`. SwiftUI: complete token set, bundled Geist + IBM Plex Mono (OFL, runtime-registered without `Bundle.module`), the Living Terminal mascot with six expression variants on the spec's 128-unit master (SVGs + regenerated 1024px icon from `scripts/gnomad_brand_assets.py`), a custom Machines/Activity/Setup tab bar (Desktop tab removed), rebuilt machine cards with one-tap connect, a Connecting screen whose timeline is driven only by real events (TCP probe → companion display prep → RDP launch) with generation-guarded Cancel, the Adapting transition, an Activity tab backed by the new `SessionHistoryStore` (ModebiCore, with tests), and restyled Setup/host setup/pairing. Native: the horizontal control bar became a 54pt draggable GNOMAD Node (side-edge snap, per-orientation persisted position) that expands into the six-row panel (Desktop → Super key, Keyboard + Keys chip, Input Mode, Display, Session, Disconnect with confirmation) behind a touch-swallowing catcher, plus a negotiation overlay that hands off on the first real frame. Viewport math (`-modebiViewerFrame`, `TOOLBAR_HEIGHT`) and touch code untouched.

**Executed verification:** `python3 scripts/validate_structure.py` (VALIDATION_OK, expectations updated for the new layout), `python3 -m pytest scripts/tests -q` (21 passed; toolbar guard tests rewritten for the Node), native mirrors byte-identical, bracket balance of the edited `.m`. **Not run:** no Swift/Xcode/xtool toolchain or iOS SDK was available, so nothing was compiled — `swift test` (ModebiCore), the xtool cross build, and all on-device checks in spec §17 are pending and must happen before merge.


## 2026-10-19 — GNOMAD UI redesign implementation (docs/redesign_concept.md)

Implemented Phases 1-6 of the visual/UX redesign plan: a GNOMAD OS design-token layer (`ModebiUI/Sources/ModebiUI/DesignSystem/` — `GnomadPalette`/`GnomadTypography`/`GnomadSpacing`/`GnomadRadius`, plain Swift color literals rather than an asset catalog, since `ModebiUI` is shared by the Xcode-built `Modebi` target and the xtool-built `ModebiLinuxApp` target and the latter has no real `actool` to compile an `.xcassets` catalog); shared primitives (`AdaptiveGeometryCardShape`, `GnomadCardBackground`, `StatusBadge`/`MachineAvailability`, and `Branding/GnomadMark` -- the hood-silhouette primary mark as SwiftUI vector `Shape`s; the full illustrated mascot is deferred, separately-approved future work); a rebuilt Machines dashboard (`SavedDesktopsView`'s cards get a prominent Connect action plus a separate edit affordance, `HostSetupView` gained real edit-mode support that preserves stored passwords/bridge ports/phone-display prefs, and a new `HostReachabilityProbe` TCP-probe actor in `ModebiCore` gives truthful Available/Offline/Unknown status for saved-but-inactive hosts); an honest connection experience (`ConnectionStageCopy` maps only the real `RDPConnectionState` cases to copy -- deliberately does not fabricate the redesign doc's proposed "PAL FOUND / NEGOTIATING SESSION" stages, since no such signal exists in `ConnectionCoordinator`/the FreeRDP bridge); the GNOMAD Node restyled on both stacks (SwiftUI pre-connect cluster gained Display/Session detail popovers; the native ObjC live-session bar in `ModebiFreeRDPDiagnosticSessionViewController.m` got a GNOMAD-tinted material, a `UIBezierPath`-drawn mark replacing its SF Symbol, and matching Display/Session action-sheet entries, while its existing `UIViewPropertyAnimator`/spring/velocity-docking motion code and `-modebiViewerFrame`/`TOOLBAR_HEIGHT` safe-area math were deliberately left untouched); and IA relabeling (tabs now read Machines/Desktop/Setup -- Activity was intentionally omitted, since no session-history data model exists and the redesign doc itself says not to ship a placeholder tab).

**Executed verification:** `xtool dev build` passed after every phase (apps/ios/ModebiLinuxApp). `python3 scripts/validate_structure.py` initially failed on a stale substring check expecting a `statusText` identifier that this redesign intentionally replaced with `ConnectionStageCopy`; updated the check to match, now `VALIDATION_OK`. `python3 -m pytest scripts/tests -q`: 20 passed. `cargo test --workspace` could not run in this environment (`cargo` not installed) -- not a concern for this change set, which touches no Rust files. Confirmed via `git diff` that the native bridge's safe-area (`-modebiViewerFrame`, `TOOLBAR_HEIGHT`) and motion (`UISpringTimingParameters`, velocity-projected docking, `modebiStopBarAnimations`) code paths have zero diff lines. The two mirrored copies of `ModebiFreeRDPDiagnosticSessionViewController.m` (`apps/ios/Modebi/RDP/Bridge/` and `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/`) were kept byte-identical by direct copy after editing and build-testing only the Linux/xtool mirror; the native Xcode (`Modebi` target, macOS-only) build of this file was not independently verified in this session.

**Real-device verification:** Installed to a physical iPhone ("CJ's iPhone") via `xtool install`. First install attempt crashed at launch with a pre-existing, unrelated packaging gap -- `ModebiLinuxApp.app`'s executable links `libfreerdp3`/`libfreerdp-client3`/`libwinpr3` but the plain `xtool dev`/`xtool install` path never embeds those `.dylib`s into the bundle, so `dyld` aborted at launch (`Library not loaded: @rpath/libfreerdp3.3.dylib`); confirmed via `idevicecrashreport` crash logs, and confirmed the same signature appears in retired crash reports predating this session, so it's not something this redesign introduced. Fixed by running the repo's existing `scripts/linux-cross/assemble-modebi-app.sh` (which this session had skipped) before `xtool install` -- it embeds the FreeRDP dylibs into `Frameworks/`, rewrites their install names to `@rpath` via `fix_install_names.py`, and copies in the two pre-compiled `.nib` files, all already documented in `scripts/linux-cross/README.md`. After that, install succeeded and the user confirmed the app launches and the redesigned Machines dashboard/connection flow/GNOMAD Node render on-device. Per that README, `xtool launch` (programmatic launch) hangs on a debugserver-attach step every time; tapping the app icon on-device is the confirmed working path.

**Pending gates:** No explicit on-device Reduce Motion accessibility-toggle test beyond code-level `accessibilityReduceMotion` gating. `HostReachabilityProbe` was not exercised against a real unreachable host on-device. Full illustrated mascot (idle/curious/success/disconnected states) and real Geist/IBM Plex Mono font files remain deferred per this plan's Phase 0 decisions -- typography currently falls back to `.rounded`/`.monospaced` system fonts. Native Xcode build of the restyled `ModebiFreeRDPDiagnosticSessionViewController.m` not independently verified (see above).

## 2026-10-19 — GNOMAD targeted branding implementation

Implemented the public-facing branding plan in `.hermes/plans/2026-10-19_022901-gnomad-targeted-branding.md`. Native `Modebi/Info.plist` and Linux-cross `ModebiLinuxApp/Info-overrides.plist` display **GNOMAD**; visible SwiftUI/error/pairing copy uses GNOMAD and tells users to run `gnomad pair`. XcodeGen now compiles an actual AppIcon asset set, and xtool packages the identical opaque 1024×1024 GNOMAD PNG through `iconPath`. The full recursive title and proposed subtitle/description are in `docs/app-store-listing.md` as a **draft, not an App Store submission**. The Debian package stages an executable `gnomad` wrapper alongside `modebi`; both route to the unchanged CLI and `modebid` control socket. README and live security/test docs explain the new command, old alias, and LAN/VPN pairing. `scripts/validate_structure.py` was updated to recognize the new public copy.

**Executed verification:** `python3 -m pytest scripts/tests -q` (20 passed, including isolated no-sudo `.deb` staging and both CLI pairing invocations), `python3 scripts/validate_structure.py` (VALIDATION_OK), `python3 scripts/validate_freerdp_spike.py` (candidate status pass), `cargo test --workspace` (all Rust tests passed), and `cargo build --release -p modebid -p modebi-cli`. `swift test --package-path apps/ios/ModebiCore` passed 99 tests (existing sendable-closure warning). `scripts/linux-cross/assemble-modebi-app.sh` built/assembled the cross-target; its built Info.plist reports `CFBundleDisplayName=GNOMAD`, `CFBundleIdentifier=systems.paperweight.modebi`, `CFBundleIconFile=gnomad-icon`, and the packaged PNG bytes match the source. `git diff --check` passed. Plain Linux `swift test` on ModebiUI fails at its pre-existing UIKit import; a standalone `swift build --build-system swiftbuild --triple arm64-apple-ios` attempt cannot locate `libtool` in this environment. Cross-target assembly nevertheless compiles the changed SwiftUI code against the iOS SDK.

**Pending external gates:** Native Xcode build/installed launcher icon, real iPhone visual review and upgrade-in-place/saved-credential verification, live host installation/pairing, App Store Connect title acceptance, legal/trademark and font/artwork rights approval, and final metadata/screenshots. None is claimed complete. The existing bundle IDs, Swift modules, UserDefaults/Keychain keys, daemon/package/socket paths, and old `modebi pair` command remain unchanged in source; the installed-device upgrade behavior still needs its real-world check. Do not stage the unrelated pre-existing `docs/renaming_candidates.md`.

## 2026-10-19 — GNOMAD public-name decision (historical planning note)

Bud chose **GNOMAD’s Not On My Actual Desk** as the intended App Store title (exactly 30 characters, no trailing punctuation); **GNOMAD** is the short device/home-screen and in-app brand. The proposed listing subtitle is **Your Linux desktop, anywhere** (confirm final copy in App Store Connect). This is a *targeted public branding pass*, **not** a global `modebi` → `gnomad` source rename. Update the Store metadata, both iOS build paths' display names, visible app text, icon, README, and pairing instructions. Make `gnomad pair` the documented host command, while retaining `modebi pair` as a working compatibility alias against the same daemon/socket. Do not rename Swift/Obj-C modules and symbols, Rust crate/package/service IDs (`modebid`, `modebi-host`), API paths, bundle ID `systems.paperweight.modebi`, UserDefaults/Keychain keys, on-disk paths, or existing repository/history. Old installs and host profiles must continue to work. The package/build staging must actually ship both CLI invocations; a UI-only command change is insufficient.

**Status at the time of this decision:** Branding and CLI changes had **not yet been implemented or tested**; see the implementation section above for current status. Implementation plan: `.hermes/plans/2026-10-19_022901-gnomad-targeted-branding.md`. Prior GNOMAD name screen found other software and pending U.S. marks; it was **not legal clearance**. Before final App Store submission, confirm title availability, trademark risk, artwork rights, and storefront metadata. Preserve the pre-existing untracked `docs/renaming_candidates.md` untouched.

## 2026-10-18 Direct Touch implementation (Phases 1-4 of the plan): code complete, partial on-device PASS

Implemented `docs/2026-10-18_155045-modebi-direct-touch-implementation-plan.md`
(itself implementing `docs/direct-touch.md`) end to end in source, following
its phase breakdown. Initially landed with no device testing at all; this
was then closed partway in the same session -- see
`docs/host-compatibility-matrix.md`'s 2026-10-18 entry for the full
account. Short version: real build verification via
`scripts/linux-cross/assemble-modebi-app.sh` (compiles every `.mm`/`.m` file
this feature touched against the real iOS SDK, not just structural text
checks) plus standalone `swift build --build-system swiftbuild --triple
arm64-apple-ios` against `ModebiCore`/`ModebiUI` individually (confirms the
SwiftUI-side rewrite actually compiles, which plain Linux `swift build`
can't check since `ModebiUI` imports `SwiftUI`/`UIKit`), then installed via
`xtool install` on Bud's iPhone. Bud tested live on the **mirrored session
only (port 3390)**: tapped icons, dragged a window, pinched to zoom,
switched input modes live via the overlay's new mode button -- "works
perfectly as far as I can tell." The plan's own stop gate ("No acceptance
claim is made from `CHANNEL_RC_OK` alone") still applies to everything
*not* in that list: the independent `modebi-phone` session (port 3389),
double-tap, long-press/context-menu, native kinetic scrolling, the
labeled absolute-mouse fallback path, keyboard-under-Direct-Touch, and
behavior across rotation are all still unverified. The native-Xcode target
remains entirely unevaluated (see below for why).

**ModebiCore (Swift, `swift test` green, 98 tests):**
- `RDPInputMode` (`directTouch` default / `mouseCompatibility`) and
  `RDPTouchTransport` (`negotiating` / `nativeRDPEI(version:features:)` /
  `absoluteMouseFallback(reason:)` / `unavailable(reason:)`) added to
  `RDPModels.swift`.
- `RDPClient` protocol gained `inputMode`/`touchTransport` and
  `setInputMode(_:) async`. `FreeRDPAdapter` forwards mode changes to the
  native bridge only while connected, resets `touchTransport` to
  `.negotiating` on every new connect/disconnect, and routes capability
  reports through the same per-attempt `SessionEventSink` closure the
  existing `connected`/`failed`/`disconnected` cases use -- a superseded
  `connect()` attempt's stale callback can never clobber live state (same
  generation-counter guard as before, now covering touch capability too).
  `FakeRDPClient` got matching test seams (`simulateTouchTransport`,
  `inputModeChangesWhileConnected`). `ConnectionCoordinator` exposes both and
  a `setInputMode(_:)` passthrough. `FreeRDPAdapter` also takes an
  `initialInputMode` override (used by the native-Xcode target, see below).

**Native bridge (Objective-C++, Linux-cross target --
`apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/`):**
- `RDPSessionView`: replaced the old "lone finger never forwarded, second
  finger promotes both to externalId 0/1, capped at two" scheme with a
  stable ID/free-list contact tracker (`kModebiMaxDirectContacts = 10`).
  Every direct touch forwards from the first finger when Direct Touch is
  active and RDPEI is confirmed native. `touchesCancelled` now sends
  `RdpeiClientContext.TouchCancel`, distinct from a clean `TouchEnd`.
  `modebiCancelAllDirectContacts` fires before any bitmap/geometry change
  and on mode/transport switches.
- `ios_freerdp.mm`/`.h`: named `ModebiTouchPhase` (Begin/Update/End/Cancel)
  replaces the old int magic shared across `RDPSessionView.mm`,
  `ios_freerdp_events.mm`, `ios_freerdp.mm`. RDPEI channel connect reads
  `GetVersion`/`GetFeatures` and reports `"native"`; channel disconnect
  reports `"unavailable"`; if the channel never shows up by the time
  `PostConnect` finishes, reports `"fallback"` -- all via a new
  `RDPSession`/`RDPSessionDelegate` method, `didUpdateTouchTransport:`.
- `RDPSessionViewController`: new `ModebiInputMode`/`ModebiTouchTransportState`
  model. Direct Touch disables every relative-pointer recognizer (tap,
  long-press, one-finger pan, two-finger wheel-emulation long-press,
  three-finger toolbar tap) and the scrollview's own local pan/pinch: no
  finger count is reserved for local viewport control. A labeled
  absolute-mouse fallback (tap = move+click, pan = move+drag, long-press =
  right-click, direct-touch-only, single-finger-only) engages only once the
  transport is decisively `fallback`/`unavailable` -- never while still
  `negotiating`, so it doesn't flash mouse semantics for a channel about to
  come up native. Mouse Compatibility restores the original recognizer set
  unchanged. Cursor visibility is centralized in one policy method: hidden
  in Direct Touch unless a new debug override is set, always shown in Mouse
  Compatibility. One `modebiReleaseHeldInputForTransition` helper (release
  any held mouse button, cancel any in-flight RDPEI contacts) runs on every
  mode change, transport change, and session teardown.
- `ModebiFreeRDPDiagnosticSessionViewController`: the floating control bar
  grew a fourth compact button (bar narrowed from 96pt to 72pt buttons to
  fit it without exceeding phone width) that opens an action-sheet mode
  menu (Direct Touch / Mouse Compatibility / debug cursor-in-Direct-Touch
  toggle) and shows live status (`Touch` / `Fallback` / `No Touch` /
  `Touch…` / `Mouse`).
- `ModebiFreeRDPLauncher`: new `setInputModeForNextSession:`/
  `setInputModeOnActiveSession:` statics and a `touchTransportHandler:`
  block parameter on `presentFromViewController:...`, mirroring the
  existing phone-display-mode plumbing pattern.
- Mirrored byte-for-byte into `apps/ios/Modebi/RDP/Bridge/` (the four files
  `scripts/tests/test_track_c_bridge.py` already enforced, plus the two
  touched headers for consistency with the pre-existing, not-test-enforced
  convention). **This does not mean the native-Xcode target builds** --
  its `RDPSessionViewController.h`/`RDPSession.h` resolve via
  `HEADER_SEARCH_PATHS` to a sibling `freerdp-ios-spike` checkout that does
  not exist in this environment and was never buildable here; the plan's
  own stop gate already disclaims native-Xcode support until that external,
  unpatched FreeRDP checkout is separately patched. The native target's
  `FreeRDPAdapter` now starts in `.mouseCompatibility` (via the new
  `initialInputMode` override) rather than `.directTouch`, since that
  target's bridge never calls `didUpdateTouchTransport:` at all and Direct
  Touch would otherwise negotiate forever with no input working.

**ModebiUI (Swift, not compilable on this Linux box -- SwiftUI/UIKit is
Apple-only, so this is reviewed but not type-checked locally):**
- Deleted `InputMode.swift` (the ModebiUI-local `directTouch`/`trackpad`
  enum that only ever changed placeholder SwiftUI state) and
  `VirtualTrackpadView.swift` (explicitly visual-only per its own doc
  comment, output never wired anywhere). `DesktopToolbar`'s picker and
  `DesktopView`'s placeholder now use `ModebiCore.RDPInputMode` directly and
  the picker's setter calls `ModebiAppState.setInputMode(_:)`, which pushes
  the change live through `ConnectionCoordinator`/`FreeRDPAdapter` and
  persists it to `UserDefaults` (`modebi.inputMode`) as the default for the
  next launch -- fresh installs still default to Direct Touch (or Mouse
  Compatibility on the native target, per above). The SwiftUI picker only
  actually reaches the live session before the native full-screen
  controller takes over the Desktop tab; the real live control is the new
  overlay menu described above, per the plan's explicit call-out that the
  SwiftUI Desktop tab is covered by the native controller while connected.
- `scripts/validate_structure.py` updated to match (dropped the two deleted
  files' checks, fixed the `DesktopToolbar.swift` needle from `InputMode`
  to `RDPInputMode`).

**Tests added, `python3 -m pytest scripts/tests` green (8 tests), `python3
scripts/validate_structure.py` green:** extended
`scripts/tests/test_track_c_bridge.py` with source-level guards for the
named phase constants, `TouchCancel` being distinct from `TouchEnd`,
`GetVersion`/`GetFeatures`/`didUpdateTouchTransport:` capability reporting,
and that Direct Touch mode disables every competing relative-pointer
recognizer and only enables RDPEI forwarding once transport is confirmed
native (UIKit isn't buildable on Linux, so these are structural/text
assertions over the `.mm`/`.h` sources, not behavioral UIKit tests).

Bud separately re-tested the same gesture set (tap/drag/pinch/mode-switch)
on the independent `modebi-phone` session (port 3389), same build, same
device: "everything checks out." See
`docs/host-compatibility-matrix.md`'s second 2026-10-18 entry. Both GRD
sessions on this host are now confirmed for that gesture set.

**Still not done, and explicitly not claimed** (see
`docs/host-compatibility-matrix.md`'s 2026-10-18 entries for the
up-to-date list): double-tap, long-press/context-menu, native kinetic
scroll in a touch-aware app, the labeled absolute-mouse fallback path
(forcing RDPEI off), keyboard focus/typing under Direct Touch, and
post-rotation accuracy are all untested. The keyboard/viewport
integration in Phase 4 of the plan was audited (RDPKeyboard's
scancode+Unicode path, AdvancedKeyboardView's arrows/function
keys/forward-delete, the overlay's utility pad) and found already
adequate; no code changes were made there.

## 2026-10-18 Saved Desktops swipe-to-delete fix

Unrelated one-off bug report: swiping a row in `SavedDesktopsView` showed a
plain red gradient and nothing was deletable. Two independent bugs in
`SwipeToDeleteRow`: the content row's `.background(.regularMaterial)` is
translucent and sat directly over the solid red delete button in the
`ZStack`, letting red bleed through the whole row at rest; and the content
row is itself a `Button` (tap-to-connect), so a plain `.gesture()` never
got priority over the nested button's own tap recognizer and swiping did
nothing at all. Fixed with an opaque `Color(uiColor: .systemBackground)`
and `.highPriorityGesture()`. Verified against the real iOS SDK
(`swift build --build-system swiftbuild --triple arm64-apple-ios`) and
confirmed working live on-device by Bud.

## Current status

As of 2026-10-16, all six MVP phases in the implementation plan have been
built and closed out with real device evidence (see the dated entries below
and in `docs/host-compatibility-matrix.md`). Two known open bugs remain:
background/foreground does not auto-reconnect (regression, see the
2026-10-16 Phase 6 entry), and clipboard does not work. The product plan
lives in:

- `Modebi_Product_ Concept.md`
- `docs/2026-10-12_003519-modebi-mvp-implementation-plan.md`

The repo is now on GitHub at `bud-diaz/modebi`. The local working copy is
`/home/bud/modebi` on potna itself (this agent runs directly on potna, no
SSH hop needed) -- it also used to get rsynced to the t640 for iOS builds
before the Linux-cross (`xtool`) path existed; see
`scripts/linux-cross/README.md`.

## 2026-10-16 portrait display request — code ready, device acceptance open

Follow-up after Bud connected the phone: `xtool devices` briefly saw `CJ’s iPhone (2)` (`00008110-000974400A23A01E`); `scripts/linux-cross/assemble-modebi-app.sh` built and assembled the full app; `xtool install --udid ...` reported `Successfully installed!`. GRD logged RDPGFX/CLIPRDR negotiation at 21:23, and Mutter still reported HDMI-2 at 3840×2160@30, but the GRD log does not identify the client or its actual framebuffer size. USB screenshot retrieval then failed (`idevicescreenshot`: no device; usbmux empty), and no phone overlay value was captured. **Signed install is verified; portrait framebuffer acceptance remains open.** Details in `docs/portrait-desktop-spike.md`. Await the exact `Fixed …` size or screenshot from the phone before proceeding to `disp` or acceptance claims.

Bud subsequently supplied an actual phone screenshot (see `docs/portrait-desktop-spike.md`): Modebi logs 720×1280 at initial bitmap/connect, then changes to 3840×2160; final overlay says **`Fixed 3840x2160 — scaled to fit, not resized`**. The landscape desktop is letterboxed. This closes the framebuffer measurement gate with a **negative** result: connection-time client portrait request does not produce a persistent portrait desktop on this mirrored GRD setup. Do not call portrait mode supported. No `disp` negotiation proof, host mode mutation, rotation/input/background/End proof. The prior paragraph's missing-screenshot/acceptance-open statement is historical pre-screenshot status, now superseded by this result.

Separate Remote Login follow-up: system GRD listens on 3389 concurrently with user mirrored GRD on 3390. After using GNOME Remote Login credentials instead of 3390 credentials, an iPhone screenshot showed a live **720×1280 GDM login screen**, but GNOME blocked `bud` login because his local session was already running; it offered a dangerous Force Stop (warned of data loss). **Do not Force Stop.** Only GDM portrait geometry is proven, not a logged-in independent desktop. Details and trade-offs in `docs/portrait-desktop-spike.md`. A separate non-logged-in account may work, but requires Bud's explicit choice and account setup; its files/app launches are separate from Bud's physical desktop.

Bud approved a dedicated `modebi-phone` account. An interactive account-creation script at `scripts/ubuntu/create-modebi-phone-account.sh` and a trusted Desktop launcher were prepared and validated; `sudo -n true` requires Bud's interactive authentication, so the account was **not created yet**. Wait for Bud to run `~/Desktop/Create Modebi phone account.desktop`, then verify `getent passwd modebi-phone` and `sudo passwd -S modebi-phone` (password set), and test a login through 3389 without terminating Bud's physical session. Details in the spike note. This is a separate login, not a companion-equipped copy of Bud's desktop.

Bud ran the launcher and logged in as `modebi-phone` from Modebi on port 3389. Screenshot `~/.hermes/cache/images/img_baf010d8bf05.jpeg` shows a real Ubuntu desktop and a persistent **`Fixed 720x1280`** label; `loginctl` confirms a remote Wayland user session for `modebi-phone` simultaneously with Bud's active local seat0 Wayland session. **Independent portrait login is verified**; first-run Welcome still visible, debug overlay obscures part of the UI, and companion controls do not automatically target the new account. See the spike note for evidence. The previous paragraph is historical pre-run status and is superseded.

At implementation start, the user-referenced `docs/2026-10-17_000000-modebi-phone-display-mode-plan.md` was not present locally; it was added to `origin/main` during this work. A separate pre-existing untracked draft plan remains at `.hermes/plans/2026-10-16_205001-modebi-portrait-desktop.md`. Followed the no-physical-monitor-change path only. Read-only host evidence and next gate are recorded in `docs/portrait-desktop-spike.md`. A new `RDPConnectionProfile(savedHost:)` selects 720×1280 for hosts with no explicit saved dimensions; manual Desktop connect requests that size by default and offers a 1280×720 retry toggle. Explicit saved width/height remain intact; no FreeRDP `disp`, host display mutation, bridge change, or physical monitor resize was attempted. Saved-host auto-connect lacks an automatic fallback on portrait rejection; manual connect is available.

RED: Docker Swift 6.0 `swift test` failed on missing selector/fields. GREEN: 83 tests passed via `docker run --rm -v "$PWD":/src -w /src swift:6.0-noble swift test --scratch-path /tmp/modebi-green` from `apps/ios/ModebiCore`; iOS SDK Swift build in `apps/ios/ModebiUI` completed; `python3 scripts/validate_structure.py` reported `VALIDATION_OK warnings=0`. `timeout 12 xtool devices` exited 124; no signed install or physical-device result. **Not done:** actual 720×1280 negotiation proof, `disp` detection, rotation/input verification, physical-monitor comparison. Stop before Task 3/4 until the device and recovery conditions in the plan are met. The unrelated dirty background-disconnect changes in `RootView.swift`, the matrix, and this handoff were preserved, not committed or staged.

## Completed

### 2026-10-16 Terminal/Files companion UI: built, real bug found and fixed, verified live on-device

Closes the real blocker flagged at the end of Phase 5/6 scoping: Task 6.2's
full user journey needs native Terminal (`pwd`/`uname -a`) and Files
(browse home dir) on the iOS side, which didn't exist. `host/modebid`'s
`terminal.rs`/`files.rs` were already real and tested (Phase 3); nothing
on the iOS side ever called them. Scope confirmed with Bud first:
minimal terminal (raw scrolling output + one command line, no ANSI/VT100
parsing -- matches the original plan's own "no terminal multiplexing UI
yet" note) and a "can't preview" placeholder for non-text files, both
picked over the fancier alternatives.

**ModebiCore additions:**
- `Bridge/ModebiBridgeModels.swift`: `FileEntry`/`DirectoryListing`/
  `TextFileResponse`/`ReadFileRequest`/`CreateTerminalRequest`/
  `TerminalSession`, mirroring `files.rs`/`terminal.rs`'s wire shapes.
- `ModebiBridgeClient` (protocol + real + fake): `listFiles`/`readFile`/
  `createTerminalSession` added alongside the existing methods.
- New `Terminal/` directory: `TerminalTransport` protocol (separate from
  `ModebiBridgeClient` since it's a persistent WebSocket connection, not
  request/response -- mirrors why `RDPClient` is its own protocol),
  `URLSessionTerminalTransport` (real), `FakeTerminalTransport` (test
  double, same shape as `FakeRDPClient`).
- `Services/TerminalCoordinator.swift` and `Services/FilesCoordinator.swift`,
  parallel to `CompanionCoordinator`. Files is stateless beyond
  `lastError` (view owns its own navigation path); Terminal owns real
  connection-state (`idle`/`connecting`/`connected`/`failed`) and an
  `output` string.
- `ModebiBridgeError` gained a shared `static func wrapping(_:)`, replacing
  three near-identical private copies across `CompanionCoordinator`/
  `FilesCoordinator`/`TerminalCoordinator`.

**ModebiUI additions:** `Features/Terminal/TerminalView.swift`
(host-control warning gate, then scrolling output + command field),
`Features/Files/FilesBrowserView.swift` (+ `FilePreviewView`, recursive
`NavigationLink` for subdirectories). `AppGridView`'s Terminal/Files icons
(disabled placeholders since Track A) now actually wire to these.

**Real bug found while verifying on-device, fixed before the feature
could be tested:** this agent's own `modebi pair`/curl testing throughout
the session kept replacing the one active companion token `modebid` keeps
(see `docs/security.md`), silently invalidating the phone's stored token.
The app showed "Host Paired" from a dead, restored token with no error
anywhere and no way back into `PairHostView` (its icon disables itself
once `isPaired` is true). Fixed in `CompanionCoordinator`: auto-clears
pairing state on any `.unauthorized` response instead of failing silently
forever, plus an explicit "Unpair" button in `SettingsView` as a manual
escape hatch. 3 new tests cover both the auto-recovery and manual path.

**Verified for real on-device** (full account in `docs/host-compatibility-
matrix.md`'s matching 2026-10-16 entry): re-paired after the fix, host
apps populated correctly. Terminal showed a genuine `bud@potna:~$` shell
prompt through the real WebSocket PTY -- the only verification
`URLSessionTerminalTransport` has ever gotten, since WebSocket tasks
don't actually work on Linux's `swift-corelibs-foundation` at all
(confirmed directly: `NSURLErrorUnsupportedURL` regardless of scheme),
so this couldn't be tested any other way. Files showed potna's real home
directory and opened a real file preview. `ModebiCore` test suite: 80/80
green (3 new for the unpair/auto-recovery fix), real iOS SDK cross-compile
still clean.

### 2026-10-16 DesktopView: real keyboard-dismiss fix shipped; portrait-clipping bug investigated at length, tabled unresolved

On-device follow-up to the 2026-10-15 entries below, driven entirely by
screenshots from Bud's physical iPhone 14 since this agent has no way to
see the screen directly.

**Fixed and confirmed working on-device:** `DesktopView`'s RDP connection
form had no way to dismiss the keyboard -- no `Done` button, no tap-outside
handling -- which also blocked switching tabs while a field was focused,
since nothing in that layout provides keyboard avoidance either. Added
`@FocusState` with a `Field` enum covering all five fields and a
`ToolbarItemGroup(placement: .keyboard)` "Done" button that clears focus.
Bud confirmed this fixed it after a fresh install.

**Not fixed, tabled for later:** `connectionCard`'s content renders wider
than the actual screen in portrait specifically (fine in landscape), with
text clipped on both edges. Spent eight device round-trips on this with
real empirical measurement, not guessing after the first two misses:

- Added `GeometryReader`-based debug overlays reporting actual measured
  sizes at each level of the view hierarchy, confirmed via screenshots:
  `TabView` content and `HomeView`'s content both correctly measure
  `390x*` (matching `UIScreen.main.bounds` exactly, also confirmed
  directly via `UIScreen`/`UIWindowScene`/key-window inspection -- all
  correctly report `390x844`). `DesktopView`'s `connectionCard`
  consistently measured `442x*`, and its parent `ZStack` `474x*`
  (`442 + 2*16pt` padding, exactly) -- so the window/UIKit layer is
  provably fine; the inflation is specific to `DesktopView`'s own SwiftUI
  view tree, and specifically inside `connectionCard`, not elsewhere in
  the app (`HomeView`, also wrapped in its own `NavigationStack`, measures
  correctly).
- Switched from numeric overlays to `.border()` outlining every row,
  which visually confirmed: the outer container (white border) matches
  the real screen bounds exactly; `connectionCard` (red border) overflows
  past it on both sides regardless.
- **Tested and ruled out, each confirmed ineffective on-device:**
  constraining the Port/Display-name `HStack`'s two `TextField`s to
  `.frame(maxWidth: .infinity)` each (zero visible change); switching the
  four-option `Picker` from `.pickerStyle(.segmented)` to `.pickerStyle(.menu)`
  (picker itself became visibly compact, card overflow unchanged);
  explicitly constraining every `Text`/`TextField`/`SecureField` row to
  `.frame(maxWidth: .infinity, alignment: .leading)` individually rather
  than relying on the VStack to cascade a width down (no change). All
  three of these individually-reasonable fixes are still in the code
  (harmless, arguably more correct regardless) except the picker style,
  which was reverted back to `.segmented` since changing it didn't help
  and wasn't an approved design change -- just a debug experiment.
- **Still unknown:** what specifically inside `connectionCard` has a
  non-shrinkable minimum width of ~442pt. Every obvious candidate (the
  two-field row, the segmented picker, unconstrained `Text` wrapping) has
  been tested in isolation and ruled out. Next person picking this up
  should bisect further by deleting half of `connectionCard`'s content at
  a time (binary search) rather than guessing at individual elements --
  that wasn't tried here due to session time, not because it's a bad next
  step.
- Debug instrumentation (all `GeometryReader`/`.border()` additions) has
  been fully removed; only the genuine keyboard fix and the
  (non-load-bearing but harmless) explicit frame constraints remain.

Bud's call: tabled rather than continuing to burn device round-trips.
Terminal/Files verification (Task 4.1+'s new UI, built but not yet
device-tested) is next.

### 2026-10-15 Real end-to-end device verification -- closes the long-standing app-launch-visibility gap

Direct continuation of the entry below, now with Bud's physical iPhone 14
plugged into potna. Full narrative (three real bugs found and fixed, in
order) in `docs/host-compatibility-matrix.md`'s matching 2026-10-15 entry
-- summary here:

- Rebuilt `apps/ios/ModebiLinuxApp` with today's actual Phase 4 code (the
  previous on-device install predated all of it) via `scripts/linux-cross/
  assemble-modebi-app.sh`, reinstalled via `xtool install`.
- **Bug 1 (red herring, ruled out):** first pairing attempt failed
  "couldn't reach host." Chased `ufw`/bind-address theories for a round --
  `ufw` turned out `inactive` the whole time (Bud confirmed via `sudo ufw
  status verbose`), and `tailscale ping` proved the mesh path was fine.
  Neither was the real cause.
- **Bug 2 (actual root cause): iOS App Transport Security.** `modebid` is
  plain HTTP by design; `ModebiLinuxApp`'s `Info-overrides.plist` had no
  `NSAppTransportSecurity` exception, so `URLSession` rejected the request
  client-side before any packet left the phone -- explaining why
  `modebid`'s journal showed zero connection attempts no matter what the
  bind address was. Fixed with `NSAllowsArbitraryLoads` after confirming
  the choice with Bud (a narrower per-IP `NSExceptionDomains` exception
  was considered and rejected as too brittle against potna's IP changing).
- Pairing then worked for real: `PairHostView`'s code-entry flow, a real
  `/v1/pair` exchange, a real token in the device's own Keychain.
- **Bug 3: companion app launch worked, but nothing appeared on the
  phone.** Tapping Calculator in the Home grid genuinely launched
  `gnome-calculator` on potna (confirmed server-side), but the Desktop tab
  just showed the manual RDP connect form -- Task 4.3's "switch to Desktop
  on launch success" never actually established a connection, it assumed
  one already existed. Fixed with a new `ModebiAppState.
  connectToSavedHostIfNeeded()` (reads the saved `HostProfile` + Keychain
  password, calls `ConnectionCoordinator.connect` if not already
  connected), called from `HomeView.launch(_:)` right before the tab
  switch. `scripts/validate_structure.py` needles updated for both changed
  files.
- **Confirmed working end to end** after rebuilding/reinstalling once
  more -- Bud's own words: "it worked, desktop tab shows calculator now."
  Real pairing -> real companion-side launch -> real auto-connected RDP
  session -> real app visibly rendered in the Desktop tab. First time this
  specific gap (every earlier entry flagged "RDP visibility unconfirmed"
  for companion-launched apps) has actually closed.

**Still not covered:** clipboard, dynamic resize negotiation, and RDP
session-type classification (mirrored vs. independent) remain exactly as
unproven as every earlier entry says. No Terminal/Files UI exists on the
iOS side (confirmed out of scope for Phase 4 earlier this session). Task
4.4's `503` session-terminate response was verified via `curl` only, not
from the device itself.

### 2026-10-15 Real potna verification of Phases 4+5's companion side

Turned out this agent's session was running directly on potna the whole
time (`hostname`/`whoami`/`loginctl` confirmed: user `bud`, real Wayland
session, `DISPLAY=:0`), not an isolated sandbox as assumed through every
earlier entry in this phase. Bud confirmed proceeding with a real install
rather than more inspection. Full account in `docs/host-compatibility-
matrix.md`'s matching 2026-10-15 entry; summary here:

- Native `cargo build --release`/`cargo test --workspace` via potna's own
  `~/.cargo/bin/cargo` (1.98.1) -- all green, same as the containerized
  runs this phase's earlier entries already reported, now also natively.
- Installed `modebid`/`modebi` as a **systemd `--user` service**
  (`~/.local/bin/` + `~/.config/systemd/user/modebid.service`,
  `systemctl --user enable --now`) rather than the real `.deb` --
  `sudo apt-get install` needs an interactive password this agent doesn't
  have. Same mechanism the `.deb`'s `postinst` relies on either way.
- **The one open question Task 5.1's entry flagged -- resolved:**
  `DISPLAY`/`WAYLAND_DISPLAY`/`DBUS_SESSION_BUS_ADDRESS` really do
  propagate into the systemd user manager's environment on potna
  automatically (confirmed via `systemctl --user show-environment` and
  the running process's own `/proc/<pid>/environ`). No `ExecStartPre`
  workaround needed after all.
- Real authenticated `/v1/capabilities` reported `appLaunch: "supported"`;
  a real `POST /v1/apps/org.gnome.Calculator.desktop/launch` actually
  started `gnome-calculator` (confirmed via `pgrep`, left open as visible
  proof). `/v1/session/terminate` returned the designed `503`/`401`, and
  a reused pairing code returned `400` -- all exactly as built, against
  the real daemon, real pairing flow, real desktop.

**What this still doesn't cover:** no physical iPhone was available this
pass (`xtool devices` was checked, stopped rather than left hanging per
this repo's own prior-documented `xtool`/`devicectl` hang behavior) -- the
iOS-side verification every entry in Phases 2-4 has been waiting on is
still outstanding and needs Bud to plug in the device and drive it
directly. `modebid` is left running under `systemctl --user status
modebid` for whenever that happens; stop it with `systemctl --user stop
modebid` if not wanted running continuously. RDP-session visibility of a
companion-launched app, clipboard, and resize remain exactly as unproven
as the entries above already say.

### 2026-10-15 Phase 5: `.deb` packaging (Task 5.1); 5.2/5.3 were already done

Per `docs/2026-10-12_003519-modebi-mvp-implementation-plan.md`'s Phase 5,
right after Phase 4 closed out (entry below). Checked first, per the
parallel-completion-plan's own note that 5.2/5.3 were "largely already
satisfied": `scripts/t640/stage-ios-build-runbook.py`, `sync-to-t640.sh`,
`install-launch-ios.sh`, and `docs/ios-device-build.md` all already exist
from earlier sessions and are substantive, not stubs -- confirmed by
reading them, not assumed. Nothing to add there. So this entry is Task 5.1
only.

**Added:**
- `host/packaging/debian/control`, `postinst`, `modebid.service`.
- `scripts/ubuntu/setup-test-host.sh`: builds `modebid`+`modebi` release
  binaries, stages and builds the `.deb` with `dpkg-deb`, installs it with
  `apt-get install`, then checks `systemctl --user is-active modebid` and
  `GET /v1/health`.

**Key decision, documented inline in `postinst`'s comment:** `modebid.service`
is a systemd **user** unit (`/usr/lib/systemd/user/`, enabled via
`systemctl --global enable` in `postinst`), not a system service. A root
system service would not inherit `DISPLAY`/`WAYLAND_DISPLAY`/
`DBUS_SESSION_BUS_ADDRESS`, which `launch.rs`'s `GtkLaunchBackend::detect()`
requires -- app launch would just report unsupported forever. This is the
plan's own "least-privilege model that can access user session/app
launching" requirement, made concrete. No firewall changes anywhere, per
`docs/security.md`.

**Verified for real, as far as this sandbox honestly allows:**
- `cargo build --release -p modebid -p modebi-cli` via Docker's
  `rust:1-slim-bookworm` -- actually compiled, not assumed.
- Built the real `.deb` with this sandbox's own `dpkg-deb` (present
  directly, no container needed) from the built binaries + packaging
  files, then inspected it: `dpkg-deb --info`/`--contents` confirm well-
  formed control metadata and the expected `usr/bin/{modebi,modebid}` +
  `usr/lib/systemd/user/modebid.service` layout.
- `systemd-analyze verify --user host/packaging/debian/modebid.service` --
  this sandbox actually runs systemd as PID 1 (unexpected but real; `ps -p
  1` confirms it), so this is a genuine syntax check, not a guess. Only
  flagged `Command /usr/bin/modebid is not executable: No such file or
  directory`, which is exactly correct -- the package was built and
  inspected but deliberately never installed (see below).

**Deliberately not done, and why:** did not run `apt-get install` or
`systemctl --global enable` for real on this sandbox. This sandbox isn't
Bud's real test host, has no logged-in graphical session for the user
unit to attach to, and installing a system package here would be a
system-wide mutation with no corresponding real target -- out of
proportion to what "verify the packaging" needed. The temp `.deb` and
staged directory used for inspection were deleted after. **The one thing
this genuinely doesn't prove, and can only be proven on potna:** whether
`DISPLAY`/`WAYLAND_DISPLAY`/`DBUS_SESSION_BUS_ADDRESS` actually propagate
into the systemd user manager's environment automatically on potna's real
GNOME/GDM session the way the `docs/host-compatibility-matrix.md`
companion-launch entry observed them present in a manually-inherited
shell -- those are not necessarily the same thing. If they don't, the fix
is a one-line addition to `modebid.service`'s `[Service]` section
importing them explicitly (e.g. via `ExecStartPre=/usr/bin/systemctl
--user import-environment DISPLAY WAYLAND_DISPLAY
DBUS_SESSION_BUS_ADDRESS` or relying on `dbus-update-activation-
environment`, whichever potna's GNOME session already does) -- not a
redesign, just something to confirm on the real machine.

Phase 6 (e2e/dogfood) is next, strictly last per the original plan, and
needs Phase 4 fully device-verified first -- which, per every entry in
this phase, hasn't happened yet. Good stopping point for a real-machine
verification pass covering Phases 4 and 5 together.

### 2026-10-15 Task 4.4: Session controls -- closes out Phase 4

Per `docs/2026-10-15_113809-modebi-phase-4-implementation-plan.md`'s Task
4.4, right after Task 4.3 (entry below). This was the one task touching
both `host/modebid` and iOS in the same step, done last and single-
threaded as the plan called for. **Scope was confirmed with Bud before
writing any code:** GRD mirrors the host user's own live GNOME login
(`docs/host-compatibility-matrix.md`), so there's no separate remote-only
session to terminate -- doing so would log the host out of their own
desktop from a phone tap. `session_control` stays `"unsupported"`; no
logout/lock logic was written. "Disconnect" needed no host-side work at
all -- it was already fully implemented in Phase 2 as
`ConnectionCoordinator.forceDisconnect()`, wired to `DesktopToolbar`'s
existing Disconnect button.

**Rust (`host/modebid`):**
- New `src/session.rs`: `SessionControlSupport` enum, mirroring `launch.
  rs`'s `LaunchSupport` pattern but with only one real variant
  (`Unsupported(String)` -- there's no "backend" to detect, unlike
  `GtkLaunchBackend`, so no trait/service wrapper was added for it).
- `lib.rs`: `AppState` gained a `session_control: SessionControlSupport`
  field (set via `SessionControlSupport::detect()` in all three
  constructors, no signature changes needed). Added `POST /v1/session/
  terminate` (previously not registered in the router at all --
  `shared/api/modebi-openapi.yaml` documented a `501 Planned` stub that
  was never wired up) returning `503 session_terminate_unsupported` with
  the real reason string. `/v1/capabilities`'s `session_control` field now
  reads from `state.session_control.status()` instead of a hardcoded
  `"unsupported"` literal.
- `shared/api/modebi-openapi.yaml`: removed `/v1/session/disconnect`
  entirely (documented why inline -- it's not a host endpoint at all) and
  rewrote `/v1/session/terminate` to the real `503`/`ErrorResponse` shape
  instead of `501 Planned`.
- New `host/modebid/tests/session.rs`: terminate reports `503` with the
  reason, requires auth (`401` without a token), and `/v1/capabilities`
  reports `sessionControl: "unsupported"`.

**iOS (`ModebiUI`):**
- New `Features/Desktop/SessionControlsView.swift`: the Disconnect/
  Terminate button pair, replacing the inline Disconnect button that used
  to live directly in `DesktopToolbar`. Terminate is driven by the real
  `sessionControl` capability string (`isTerminateSupported ==
  (sessionControlSupport == "supported")`), not a hardcoded `false`, so it
  flips on automatically if a later release adds real support -- same
  precedent as `app_launch`/`terminal`. Disabled-state reason surfaced via
  `.help(_:)`.
- `DesktopToolbar.swift`/`DesktopView.swift`: threaded
  `appState.companionCoordinator.capabilities?.sessionControl` through to
  `SessionControlsView`.

**Verified for real, both sides:**
- `cargo test --workspace` in `host/` via Docker's `rust:1-slim-bookworm`
  (pulled fresh this session) -- genuinely compiled and ran, not just
  structurally checked: all tests green including the 3 new `tests/
  session.rs` cases, and the pre-existing suite (pairing/launch/files/
  terminal) unaffected.
- `swift test` via Docker's `swift:6.0-noble` -- `ModebiCore`'s 58 tests
  still green (this task didn't touch `ModebiCore`, confirms no
  regression).
- `scripts/linux-cross/README.md`'s "Quick path" recipe -- `ModebiUI`
  compiled clean against the real iOS 27 SDK with
  `SessionControlsView`/`DesktopToolbar`/`DesktopView` changes included
  (`Build complete!`, 19.38s).
- Updated `scripts/validate_structure.py`'s needles for every new/changed
  file on both sides.

**What this still doesn't prove:** no simulator/device run, so no visual
check of the new Disconnect/Terminate button pair or the `.help()` tooltip
(which has no visible effect on iPhone touch anyway -- it's
accessibility-only there, a known iOS limitation of that API, not a bug).
No potna run confirming `/v1/capabilities` reports `sessionControl:
"unsupported"` against a real `modebid` process, though the behavior is
deterministic and covered by `tests/session.rs` against the real router.
**This closes Phase 4's four tasks (4.1-4.4).** What's left per the
original plan: Phase 5 (`.deb` packaging) and Phase 6 (e2e/dogfood),
neither started, plus the standing device-verification debt every entry
in this phase has flagged -- nothing in Phase 4 has been seen running on
a simulator, device, or against a live `modebid` yet.

### 2026-10-15 Task 4.3: Wire app discovery/launch to the Home grid

Per `docs/2026-10-15_113809-modebi-phase-4-implementation-plan.md`'s Task
4.3, right after Task 4.2 (entry below). This closes out Phase 4's
iOS-only tasks (4.1-4.3); only Task 4.4 (session controls, touching both
`host/modebid` and iOS) is left.

- `RootView.swift`: added `refreshCompanionAppsIfPaired()`, called once on
  launch (new `.task`) and every time `scenePhase` becomes `.active` (in
  the existing `onChange(of: scenePhase)` handler, alongside
  `connectionCoordinator.handleScenePhase`). `CompanionCoordinator.pair`
  already refreshed once right after a successful pair (Task 4.1); this
  covers "launch already paired" and "foreground while paired," the other
  two refresh triggers the plan called for.
- `HomeView.swift`: `onSelectHostApp` now actually calls
  `companionCoordinator.launchApp(_:host:)`. Success switches to Desktop;
  failure shows a new `LaunchErrorBanner` (message + an always-available
  "Open Desktop" button) instead of trapping the user on Home, per the
  plan's explicit requirement. Added `.searchable(text:)` filtering
  `hostApps` by name -- only the discovered-apps section is filtered; the
  fixed Desktop/Terminal/Files/Pair-Host icons are unaffected since they
  don't depend on `hostApps` at all.
- Left `AppGridView`'s disabled Terminal/Files icons untouched -- wiring
  those to real UI isn't itemized under any Task 4.1-4.4, so it's out of
  scope here, not an oversight.
- Updated `scripts/validate_structure.py`'s needles for `RootView.swift`/
  `HomeView.swift`.

**Verified the same real way as Task 4.2**, not just structurally: `swift
test` via Docker's `swift:6.0-noble` still 58/58 green in `ModebiCore`
(untouched by this task, confirms no regression), and the `scripts/
linux-cross/README.md` "Quick path" recipe (`swift build --build-system
swiftbuild --triple arm64-apple-ios --toolset ...`) compiled both
`ModebiCore` and `ModebiUI` clean against the real iOS 27 SDK with all of
this task's changes included (`Build complete!`, 17.35s).

**What this still doesn't prove:** same gaps as the 4.2 entry -- no
simulator/device run, so no visual check that the search field, the error
banner, or the "Open Desktop" fallback actually look or feel right, and no
live `modebid` to discover real apps from or actually launch. All of this
is exercised against `FakeModebiBridgeClient` in `CompanionCoordinatorTests`
only. The original Phase 4 plan's full device-verification walkthrough
(pair → see discovered apps → launch one → confirm Desktop switch →
disconnect, recorded in `docs/host-compatibility-matrix.md`) hasn't
happened yet for any of 4.1-4.3 -- that still needs potna. Task 4.4
(session controls) is next; per the scope decision already recorded in the
Phase 4 plan doc, it stays a capability-reporting change only (`session_
control: "unsupported"`), not real host logout/lock logic.

### 2026-10-15 Task 4.2: Pairing UI, and a real way to compile ModebiUI in this sandbox

Per `docs/2026-10-15_113809-modebi-phase-4-implementation-plan.md`'s Task
4.2, right after Task 4.1 (entry below).

- Added `apps/ios/ModebiUI/Sources/ModebiUI/Features/Hosts/PairHostView.swift`:
  code-entry `Form` (same `sensoryFeedback`/error-tick conventions as
  `HostSetupView`), calls `appState.companionCoordinator.pair(code:host:)`.
  Stays open after a successful pair to show capabilities instead of
  dismissing immediately -- a sheet that closes itself before the user can
  read anything defeats the point of showing capabilities at all.
- Added `apps/ios/ModebiUI/Sources/ModebiUI/Features/Shared/
  CompanionCapabilitiesView.swift`: the four-row capability readout,
  shared between `PairHostView` and `SettingsView` rather than duplicated.
- `HomeView.swift`'s `onPairHost` stub now presents `PairHostView` as a
  `.sheet`. `SettingsView.swift` gained a "Companion" section showing
  capabilities while paired (was previously only static `Connection`/
  `Safety` sections, and had no test-needle coverage in
  `validate_structure.py` at all until this entry).
- Updated `scripts/validate_structure.py`'s needles for all of the above.

**Found a real way to compile `ModebiUI` in this sandbox, not just
structurally check it** -- correcting the "not compiled anywhere" caveat
the Task 4.1 entry above had to add mid-write. This sandbox has
`~/.swiftpm/swift-sdks/darwin.artifactbundle` (a real iOS 27 SDK,
provisioned by a prior `xtool sdk build`) and a working `swiftly` Swift
6.4.1 toolchain -- just not reachable the obvious way. Reading `xtool`'s
own source (`~/repos/xtool/Sources/PackLib/BuildSettings.swift`) showed
the actual recipe: SwiftPM's alternate `swiftbuild` build system plus
`XCODE_EXTRA_PLATFORM_FOLDERS`/`PATH` pointed at the bundle's toolset. Full
recipe now documented in `scripts/linux-cross/README.md`'s new "Quick
path" section. Ran it for real:

```
cd apps/ios/ModebiUI && XCODE_EXTRA_PLATFORM_FOLDERS=... PATH=... SDKROOT= \
  swift build --build-system swiftbuild --triple arm64-apple-ios --toolset ...
Build complete! (19.71 secs)
```

This compiled every file in both `ModebiCore` and `ModebiUI` (SwiftPM
builds the dependency first) against real SwiftUI/Foundation on the actual
iOS SDK -- not a Linux stand-in, not a structural needle check. That
retroactively confirms Task 4.1's `ModebiAppState.swift`/`HomeView.swift`
edits compile too, and now confirms this entry's `PairHostView.swift`/
`CompanionCapabilitiesView.swift`/`SettingsView.swift` changes compile as
well.

**What this still doesn't prove:** this only compiles -- an
`arm64-apple-ios` binary can't execute on this `x86_64-unknown-linux-gnu`
host, so no simulator run, no on-device run, no visual check of
`PairHostView`'s layout, and `ModebiUI` still has no test target so there's
nothing to run even if it could execute. No pairing against a real
`modebid` on potna has happened -- the expired/reused-code error paths are
only covered by Task 4.1's `CompanionCoordinatorTests` against
`FakeModebiBridgeClient`, not a live host. Task 4.3 (wiring app discovery/
launch to the Home grid) is next and untouched by this entry.

### 2026-10-15 Task 4.1: ModebiBridgeClient, actually compiled and tested this time

Per `docs/2026-10-15_113809-modebi-phase-4-implementation-plan.md`'s Task
4.1, now that Tracks A and B are merged (entry below).

- Added `apps/ios/ModebiCore/Sources/ModebiCore/Bridge/`:
  `ModebiBridgeModels.swift` (`PairRequest`/`PairResponse`/
  `CapabilitiesResponse`/`LaunchResponse`, matching `shared/api/
  modebi-openapi.yaml` and `host/modebid/src/lib.rs`'s camelCase wire
  shapes field-for-field), `ModebiBridgeClient.swift` (protocol, `baseURL`/
  `token` passed per call rather than stored, mirroring how `RDPClient.
  connect(_:password:)` takes its profile per call instead of at
  construction), `URLSessionModebiBridgeClient.swift` (real
  implementation), `FakeModebiBridgeClient.swift` (scripted test double),
  `ModebiBridgeError.swift` (`.unauthorized`/`.network`/`.decoding`/
  `.server`, collapsing `auth.rs`'s `401 missing_token`/`403 invalid_token`
  into one `.unauthorized` case since both mean "re-pair").
- Added `Services/CompanionTokenStore.swift` (Keychain-backed, same shape
  as `KeychainCredentialStore` but a distinct service string so the RDP
  password and companion token rotate independently) and `Services/
  CompanionCoordinator.swift` (`@Observable @MainActor`, parallel to
  `ConnectionCoordinator`: owns `isPaired`/`hostApps`/`capabilities`/
  `lastError`, methods `pair(code:host:)`/`refreshApps(for:)`/
  `launchApp(_:host:)`/`restoreSavedPairing(for:)`).
- Added `HostProfile.companionBaseURL` (derives `http://<host>:<bridgePort
  ?? 8765>`).
- `ModebiAppState` (ModebiUI) now owns a `companionCoordinator` alongside
  `connectionCoordinator`; deleted the `isCompanionPaired`/`hostApps` stub
  properties Track A left as MVP placeholders -- `HomeView` now reads
  `appState.companionCoordinator.isPaired`/`.hostApps` directly, the same
  way it already reads `connectionCoordinator.state` directly.
  `onPairHost`/`onSelectHostApp` stay empty stubs; wiring them is Task
  4.2/4.3, not this one.
- Updated `scripts/validate_structure.py`'s needle list for all of the
  above (new files + the `ModebiAppState.swift`/`companionCoordinator`
  rename), per the same convention Track A/B used when their own shapes
  changed.

**This was actually compiled and tested, not just structurally checked --
a first for this plan's Swift side.** This sandbox has no `swift`/`cargo`
on `PATH` (same gap every prior entry flagged), but it does have a working
Docker daemon with a `swift:6.0-noble` image already pulled. `docker run
--rm -v "$PWD":/workspace -w /workspace/apps/ios/ModebiCore swift:6.0-noble
swift test` actually built and ran all of `ModebiCoreTests` on Linux: 58/58
green, including the 20 new tests across `ModebiBridgeClientTests.swift`
(contract tests against a stubbed `URLProtocol`, covering request shape,
header presence, and the `401`/`403`→`.unauthorized` collapse),
`CompanionCoordinatorTests.swift`, and `CompanionTokenStoreTests.swift`.
This caught one real bug before it ever reached a device: `URLSession`/
`URLRequest`/`HTTPURLResponse` live in the separate `FoundationNetworking`
module on Linux, not `Foundation` -- fixed with a `#if canImport
(FoundationNetworking)` import in both the production file and its test.
Also had to mark the test file's lock-protected static stub storage
`nonisolated(unsafe)` for Swift 6's strict concurrency checker.

**What this does NOT prove:** `ModebiUI` still cannot build on Linux at
all -- confirmed directly (`swift build` in `apps/ios/ModebiUI` under the
same Docker image fails with `no such module 'SwiftUI'`), since every file
there imports SwiftUI and no open-source SwiftUI exists for Linux. This
corrects the original parallel-completion-plan's aspirational claim that
"ModebiUI doesn't need Darwin-only APIs" for Task 2.2 -- that was never
actually true, just never checked until now.

**Correction, same session, right after writing the paragraph above:** it
turned out this sandbox *does* have an iOS SDK artifact bundle already
provisioned (`~/.swiftpm/swift-sdks/darwin.artifactbundle`, from a prior
`xtool sdk build`) and a real toolchain (`swiftly`) to drive it -- just not
reachable via a plain `swift build --swift-sdk`, which fails on Linux with
"unable to find platform for 'iphoneos'". See
`scripts/linux-cross/README.md`'s new "Quick path" section (added in the
Task 4.2 entry below) for the actual working recipe. So `ModebiAppState.
swift`/`HomeView.swift` **were** compiled for real against the iOS 27 SDK
this session after all, just not at the time this paragraph was first
written -- see the 4.2 entry below for the actual build output. No
device/potna run against a live `modebid` has occurred yet either --
`URLSessionModebiBridgeClient` is verified against a stubbed `URLProtocol`
only, not a real socket. Tasks 4.2 (pairing UI) and 4.3 (wiring app
discovery to the Home grid) are next and untouched by this entry.

### 2026-10-15 Tracks A and B merged into main

`track-a-ios-shell` (iOS shell, entries below) and `track-b-rust-companion`
(Rust companion: real pairing, app launch, files, terminal -- see Codex's
own commit `0b8bbbf` for the full account) merged into `main` with zero
file-level conflicts, confirming the parallel-completion-plan's premise
that the two tracks touch disjoint trees.

Verified before merging, not just assumed: `cargo test` in `host/` is
19/19 green (including the 16 new pairing/launch/files/terminal tests).
`shared/api/modebi-openapi.yaml`'s changes were pure additions -- the
pre-existing `/v1/apps` response shape (`DesktopApp`'s
id/name/genericName/icon/categories/launchable fields) is untouched, so
Track A's `HostApp.swift` Swift mirror (written against the pre-Track-B
contract) stays valid without edits. `/v1/capabilities` now reports real
runtime-derived `app_launch`/`files`/`terminal` support instead of the
old `"planned"` stub.

`scripts/validate_structure.py`'s `check_host_companion_scaffold()`
needles were stale against Track B's real implementation (it checked for
the old `MODEBI_DEV_TOKEN` env-var stub; Track B replaced that with
`pairing.rs`'s real `PairingManager` and moved the router/`AppState` out
of `main.rs` into `lib.rs`) -- updated the checker to match the real
shape rather than the code to match the old checker. `d42aefa`.

**What's still unverified:** the iOS side (Track A) has no Swift
toolchain in this sandbox -- still only hand-checked and structurally
validated, not compiled or device-tested; see the entry below for that
caveat in full. The Rust side's potna manual verification (pairing/
launch/terminal) is Codex's own account in `docs/host-compatibility-matrix.md`,
not independently re-run here.

### 2026-10-15 Track A (iOS shell): onboarding, real Home grid, keyboard/trackpad toolbar

Per `docs/2026-10-15_103530-modebi-parallel-completion-plan.md`'s Track A, on branch
`track-a-ios-shell`, closing out the rest of Phase 2 (Tasks 2.2/2.3/2.4) while a separate
Track B works the Rust companion (Phase 3) in parallel.

- **Task 2.2** (onboarding): `ModebiAppState` now owns `HostProfileStore`/
  `KeychainCredentialStore`, loads any saved profile at init, and exposes
  `completeOnboarding(profile:password:)`. Added `OnboardingView` → `HostSetupView` →
  `ConnectionTestView`. `RootView` now shows `OnboardingView` instead of the `TabView`
  while `hostProfile == nil`. `HostSetupView`'s "Test connection" is a format check only
  (non-empty host, port 1-65535) -- there is no companion bridge client yet (Task 4.1) to
  actually probe reachability, so it never claims more than that.
- **Task 2.3** (Home grid): added `HostApp` to ModebiCore (mirrors `host/modebid/src/
  apps.rs`'s `DesktopApp` JSON shape field-for-field, for Task 4.3 to decode directly
  later -- not wired to a live companion yet). `ModebiAppState` gained `isCompanionPaired`
  (always `false` for now) and `hostApps` (always empty for now). Split the old 61-line
  `HomeView` stub into `HomeDockView` (host name + live connection-state strip),
  `AppGridView` (Desktop/Terminal/Files/Pair-Host + discovered host apps, Terminal/Files/
  host-apps disabled with a "Pair Modebi Host to unlock" message until paired), and
  `ModebiAppIcon` (shared icon button, replacing the old private `HomeShortcut`).
- **Task 2.4** (keyboard/trackpad): added `ConnectionCoordinator.sendKeyboardShortcut`
  passthrough (mirrors the existing `toggleKeyboard` passthrough) with a new coordinator
  test. `KeyboardToolbar` only wires shortcuts the ObjC bridge already implements --
  `ModebiFreeRDPSessionLauncher.objcShortcut` only maps `.escape/.tab/.enter/.arrow*/
  .ctrlAltDelete`, so standalone Ctrl/Alt/Super modifier buttons are deliberately not
  included; adding them needs new `RDPKeyboardShortcut` cases and matching ObjC bridge
  entries together, not a Swift-only toolbar button that would silently no-op. A
  dedicated toolbar right-click button was skipped for the same reason -- direct touch
  already gets a real right-click via `RDPSessionViewController.mm`'s own long-press
  gesture recognizer (`PTR_FLAGS_BUTTON2`), confirmed by reading that file, so there's
  nothing to add there either. `VirtualTrackpadView` is a visual-only drag surface shown
  by `DesktopSurfacePlaceholder` when `InputMode.trackpad` is selected; it reports drag
  deltas on-screen but does not forward them anywhere -- there's no pointer-delta
  transport in `RDPClient` yet, matching the existing honesty precedent set by
  `FreeRDPAdapter.resize` (informational-only, documented as such).

**What this does NOT prove:** no Swift toolchain (`swift`/`xcodebuild`/`xcodegen`/
`xtool`'s SDK bundle) was available in this session/sandbox, unlike the toolchain
`swiftly`-provisioned in earlier sessions per the entries below -- every file here was
written and manually re-checked (brace/paren balance, call-site signatures, the banned
`fatalError(`/`try!` patterns) but **not compiled, not unit-tested, not run on
simulator or device.** `scripts/validate_structure.py` passes (new needle coverage added
for every new/changed file) but that is a substring/structural check, not a build.
Do not mark Tasks 2.2/2.3/2.4 done until `swift test` runs green for the new
`ConnectionCoordinatorTests.coordinatorForwardsKeyboardShortcutToClient` case and a real
device/simulator pass exercises onboarding, the Home grid, and the keyboard/trackpad
toolbar. Track B (Rust companion, Phase 3) and Phase 4 integration are unaffected and
untouched by this entry.

### 2026-10-14 Real RDP session confirmed working through the Linux-built Modebi app

Follow-up to the entry below. Bud tried an actual RDP session launch in the
just-installed Linux-built Modebi app and it crashed instantly. Pulled the
device's crash report directly over USB (no t640 needed — downloaded
`libimobiledevice-utils`/`idevicecrashreport`/`idevicesyslog` as plain `.deb`s
via `apt-get download` + `dpkg -x`, no root needed) and, since the `.ips`
report didn't include the NSException's text, ran `idevicesyslog` live while
Bud retried to catch it: `-[__NSDictionaryM mutableDeepCopy]: unrecognized
selector sent to instance`.

`mutableDeepCopy` is a category FreeRDP's `TSXAdditions.m` adds to
`NSDictionary`. Classic missing-`-ObjC`-linker-flag issue: `-Xlinker
-dead_strip` was dropping `TSXAdditions.o` from `ModebiRDPBridge`'s static
archive because nothing else referenced any externally-visible symbol in
it — the category method silently never registered, which only shows up as
a runtime crash the first time something calls it, not a link error. Added
`-Xlinker -ObjC` to `ModebiRDPBridge`'s linker flags in `Package.swift`
(forces the linker to pull in every object file from the target's archive
regardless of cross-references), rebuilt, reinstalled.

**After the fix, the full RDP session path was exercised and confirmed
working**: real connect, render, pointer click/select, keyboard input, and
a clean disconnect via the End button, all on the physical iPhone through
`apps/ios/ModebiLinuxApp`. This supersedes the "no actual RDP connection
proven" caveat in the entry below — that gap is now closed.

### 2026-10-14 Applied the Linux cross-build to the real Modebi app, not just FreeRDP's demo

Follow-up to the entry below. Extended the proven FreeRDP-demo-app pipeline to
build **the actual Modebi app** — `ModebiCore` + `ModebiUI` + the real bridge
(`ModebiFreeRDPLauncher`/`ModebiFreeRDPDiagnosticSessionViewController`) +
the FreeRDP vendor Objective-C classes those depend on
(`RDPSession`/`ComputerBookmark`/`RDPSessionViewController`/etc., which
`project.yml` compiles directly into the app target, not into
libfreerdp3/libwinpr3). Committed as a second real build path at
`apps/ios/ModebiLinuxApp/` (a SwiftPM package xtool builds directly),
alongside — not replacing — the official XcodeGen/Xcode path. **Installed
and launched successfully on the physical iPhone three times**, including
the final run from the exact committed repo state with nothing left in
`/tmp` scratch paths.

Two SwiftPM-specific snags, both resolved and documented in
`scripts/linux-cross/README.md`:
- Swift's module-dependency scanner (triggered by `import ModebiRDPBridge`)
  doesn't honor a C target's private `cSettings` unsafe `-I` flags the way
  compiling the target's own sources does — only its public `include/`
  directory. Fixed by flat-copying every header the bridge needs (Modebi's
  own plus FreeRDP's vendor headers) into that directory; quote-includes
  resolve relative to the including file regardless, and angle-includes
  needed the real `freerdp/`/`winpr/` subdirectory structure copied in.
- The linker needed the FreeRDP vendor `.m` files (`Additions`/`FreeRDP`/
  `Misc`/`Models`/`Views` + two `Controllers` files) added to the bridge
  target too, renamed `.mm` so clang treats them as Objective-C++ without
  Xcode's per-file flag override — `project.yml` compiles these straight
  into the app target, they aren't part of the C libraries.

Made `fix_install_names.py` (the from-scratch Mach-O patcher, since there's
no `install_name_tool` on Linux) more robust along the way: added an
`--auto-rpath` mode that detects whatever absolute path is actually
embedded in a dylib rather than assuming it matches the current
`$MODEBI_FREERDP_LINUX_ROOT` — the exact-string mode silently did nothing
when I moved a prebuilt FreeRDP checkout to its documented location
(`~/freerdp-ios-spike-linux/FreeRDP`) after building it elsewhere, which
would have shipped an app bundle with stale absolute-path dependencies.

**What this still doesn't prove:** no actual RDP connection has been made
through this pipeline — only that the app launches and presumably shows its
Home/Desktop/Settings tabs (not separately confirmed by screenshot).
`xtool launch` (programmatic) hangs on a debugserver-attach step every
time; only tapping the icon on the device was verified. Signing uses
whatever Apple ID `xtool auth` has configured, not Modebi's own team/bundle
provisioning. The vendor source/header copies under
`apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/` are real copies, not
generated or symlinked — they will drift if the official FreeRDP patch or
Modebi's own bridge files change, and there's no sync script yet. The
official t640/XcodeGen path and this one still have unmerged FreeRDP patch
sets (see the overlay-patch note in the entry below).

### 2026-10-14 Proved a Linux-native cross-build for FreeRDP's iOS client, while t640 kept dropping off the network

Separate from (and not a replacement for) Task 0.2's t640/Xcode pipeline: while
t640 cycled through repeated freezes/network drops this session (see entries
below — a hardware/driver issue, not something these build attempts caused),
investigated whether FreeRDP's `client/iOS` demo app could be built entirely
on this Linux machine instead, using the Swift toolchain + Darwin SDK bundle
already provisioned for `xtool`. It worked, end to end:

- Cross-compiled FreeRDP + OpenSSL + every Objective-C bridge file for
  arm64-apple-ios using a custom CMake toolchain (clang + `ld64.lld` +
  `libclang_rt.ios.a` for the `__isPlatformVersionAtLeast` builtin clang
  emits for `@available(...)` checks — not present in the SDK's own `.tbd`
  stubs). Needed two small Linux-gated CMake overrides (`CMAKE_HOST_SYSTEM_NAME
  STREQUAL "Linux"`) since FreeRDP's own `ExternalOpenSSL.cmake`/
  `ExternalFreeRDP.cmake` assume `xcrun`/Xcode-specific paths and CMake's
  generic `CMAKE_FIND_ROOT_PATH`-prefixed `find_library` search (which only
  tries `<root>/usr/lib`-style suffixes, not the flat `Frameworks/` layout
  our OpenSSL install actually uses).
- `FixupBundle.cmake`'s `fixup_bundle` call doesn't support `.app` bundles
  outside the Xcode generator ("*NOT* handled - .app directory case");
  worked around by hand-copying the needed dylibs into the bundle and
  writing a from-scratch Mach-O load-command patcher (`fix_install_names.py`,
  since there's no `install_name_tool` on Linux) to rewrite absolute
  build-path dependency/ID strings to `@rpath/...`.
- The resulting signed `.app` (via `xtool install`, which handles signing
  itself using its own Apple Developer Services auth — not Modebi's
  team/provisioning) installed and crashed instantly on launch:
  `NSInternalInconsistencyException`, `'Could not load NIB in bundle: ...
  with name 'BookmarkListView''`. Root cause: raw `.xib` files were being
  copied into the bundle uncompiled — Xcode normally runs `ibtool --compile`
  as an automatic build-phase step that this plain Ninja/CMake build never
  replicated. Compiled the five `.xib` files to `.nib` on t640 directly via
  `ibtool` (a few seconds, not a build — low risk, see the freeze entries
  below for why that distinction mattered), copied them back, reinstalled.
  **The app launched successfully** on the physical iPhone.
- Everything reusable from this (toolchain file, the install-name patcher,
  and the FreeRDP CMake overrides as a separate not-yet-merged overlay
  patch) is committed under `scripts/linux-cross/`; see its `README.md` for
  the full recipe and — importantly — what this does **not** prove (nothing
  about Modebi's own app/bridge was built this way; `ld64.lld` itself warns
  it doesn't fully support iOS linking, and this is one binary's worth of
  evidence, not a guarantee).
- The CMake overrides are host-gated no-ops on macOS, so folding them into
  the official `0001-ios-integration.patch` should be safe, but wasn't done
  yet — regenerating that combined patch needs the same byte-identical
  `git diff` dance documented in the patch-fix entry below, which needs
  t640 stable long enough to do it, which it wasn't this session.

t640 itself kept dropping during this same window, independent of the Linux
work above: a **fourth** freeze (idle, shortly after a successful Makefiles
configure — likely Spotlight re-indexing the freshly-cloned FreeRDP tree,
mitigated afterward with `.metadata_never_index` markers; see the
third-freeze entry below), a **fifth** freeze (during the actual bounded
`make -j1` build itself, this time with the Spotlight mitigation already in
place, so that wasn't sufficient either), and a **sixth** full network drop
mid-`git clone` while idle-ish (regenerating the official patch on t640,
below). Bud confirmed this network-drop pattern predates Modebi entirely and
matches `~/t640-hackintosh/STATUS.md`'s documented "native compilation
destabilizes the Realtek NIC under CPU load" finding, plus a separately
noted "network drops unpredictably, independent of load" pattern in that
project's own `HANDOFF.md`. Given this, **do not keep attempting the t640
Makefiles build as the main path without the user present to physically
power-cycle between attempts** — it is a known, pre-existing hardware/driver
instability, not something fixable from the Modebi repo, and the Linux path
above is the more productive place to invest further effort for now.

### 2026-10-14 Third t640 freeze during Task 0.2 framework build; switched to Makefiles generator

With t640 back up, staged a fresh Modebi snapshot at `~/modebi-task02` and launched the
bounded (`--parallel 1`, OpenSSL pinned to `-j1`) Xcode-generator build from
`stage-freerdp-ios-spike-runbook.py`, detached via `nohup ... & disown` (no `tmux` on
t640) so it would survive the SSH session. It started normally (`git clone` observed
running, reparented to launchd). ~20 minutes later the machine was unreachable
(`ssh`/`ping` both "Destination Host Unreachable"); Bud confirmed it was **physically
frozen, screen unresponsive**, and had to hard power-cycle it. This is the third freeze
from essentially this same build step (see the two entries below).

Root-cause read: OpenSSL's `BUILD_COMMAND` is already hardcoded to `make -j1 build_sw`
directly in the patched `client/iOS/cmake/ExternalOpenSSL.cmake`, independent of any
outer generator flag — so OpenSSL was almost certainly not the cause this time. The
likely gap is that `cmake --build ... --parallel 1` with the Xcode generator only
throttles target-level scheduling; Xcode's own build system still compiles files
*within* a target using every core by default, and nothing in the prior runbook capped
that. On this 4-core/8GB box that's apparently still enough to lock the whole machine.

Rewrote `scripts/t640/stage-freerdp-ios-spike-runbook.py` (`7019189`) to drop the Xcode
generator entirely: plain CMake Unix Makefiles + `make -j1`, so single-threaded
compilation is enforced by the actual build tool instead of a flag that may not be
honored uniformly. Moved the OpenSSL preflight check to run right after patching,
against the patched source file directly (generator-independent) rather than parsing
Xcode-generated `Script-*.sh` files that only exist with `-G Xcode`. Targets a new
clone dir, `FreeRDP-task02-makefiles` — `FreeRDP-task02-bounded` was left mid-build by
the frozen run and should not be reused/resumed blindly without inspecting it first.
**Not yet executed.** The Makefiles generator's output directory layout is unknown
until it actually runs, so `apps/ios/project.yml`'s current Xcode-shaped framework
paths will need updating once that's observed — planned as a separate follow-up step,
not bundled into the same long-running script this time, so a partial success doesn't
get buried in one all-or-nothing log.

Also fixed (`0f7596d`): `scripts/validate_structure.py` still pointed at the
pre-restructuring file paths from the ModebiCore/ModebiUI split two sessions ago and was
failing (`ERROR: missing apps/ios/Modebi/RDP/RDPClient.swift` etc.) — missed running it
after that refactor. Updated to the real paths and added coverage for Tasks 2.1/2.2,
which it never had. Both Linux validators (`validate_structure.py`,
`validate_freerdp_spike.py`) pass again.

**Do not attempt the framework build again without first confirming t640 is stable**
(not just pingable — watch `uptime`/load for a few minutes) and reading this entry.

### 2026-10-14 Pivoted portable logic off t640 after it went unreachable; Tasks 2.1/2.2 done on Linux

t640 (`192.168.77.2`) was unreachable (`ping`/`ssh` both returned "Destination Host Unreachable") for this entire session, continuing the freeze/overload blocker recorded below. Since every remaining Phase 0-2 task in `docs/2026-10-14_110338-modebi-phases-0-2-closeout.md` previously assumed t640 for any build/test, Bud approved a scoped pivot instead of waiting:

- Verified a local Swift 6.4.1 toolchain (`swiftly`) plus a Darwin SDK artifact bundle (built earlier via `xtool sdk build` from `~/Downloads/Xcode_27.xip`) are already set up on this Linux machine, and that `xtool` is authenticated with an ASC API key with the physical iPhone 14 ("CJ's iPhone (2)") visible over USB.
- Confirmed raw `clang`/`ld64.lld` invocations against this SDK are not plug-and-play (TAPI/arch mismatches against the wrong `iPhoneOS.sdk` vs. `iPhoneOS27.0.sdk`), but `swift build`/`xtool dev build` drive the same toolchain correctly and produced a real signed-for-device SwiftUI app end to end. Cross-compiling and linking the actual FreeRDP C/ObjC++ bridge this way (CMake + manual linker-flag archaeology, no `cmake`/`ninja` installed) was judged a multi-hour, uncertain spike and explicitly **not** attempted — Bud chose the narrower, safer path below instead.
- **Restructured** `apps/ios/Modebi` into two local SwiftPM packages (`ee5ee8b`): `ModebiCore` (RDPClient protocol, RDPModels, FakeRDPClient, FreeRDPAdapter, FreeRDPBookmarkDraft, HostProfile, ConnectionCoordinator — all FreeRDP-bridge-independent) and `ModebiUI` (Home/Settings/Desktop views, RootView, ModebiAppState — Apple-only, depends on ModebiCore). `ConnectionCoordinator.handleScenePhase` now takes ModebiCore's own `AppLifecyclePhase` instead of SwiftUI's `ScenePhase` so the package has zero SwiftUI dependency. The Xcode app target (via `apps/ios/project.yml`) now depends on both packages for the pieces that used to live directly in it; the ObjC bridge files, `ModebiFreeRDPSessionLauncher.swift`, and `ModebiApp.swift`'s composition root are unchanged in kind, just updated to `import ModebiCore`/`ModebiUI`.
- This let the pre-existing 7 tests (`RDPClientContractTests`, `ConnectionCoordinatorTests`) run with `swift test` **natively on Linux** (real x86_64 ELF binary, not cross-compiled) — confirmed green. Both packages were also sanity cross-compiled against the real Darwin `arm64-apple-ios27.0` SDK via `xtool dev build`; they compile cleanly, with only the expected "undefined symbol: main" link error from the library-only sanity harness (no `@main`/bridge wiring in either package, by design).
- Implemented **Task 2.1** (`5cee53d`): `HostProfileStore`, UserDefaults-backed with an injectable `UserDefaults` instance, versioned Codable payload, host/port validation (throws instead of silently defaulting to 3389). `HostProfile` gained `username`/`security` fields the plan expects. 6 new tests (empty/save/relaunch/replace/corrupt/invalid-port), red-then-green on Linux.
- Implemented **Task 2.2** (`3eba055`): `KeychainCredentialStore` against an injected `KeychainAccessing` protocol (tested via a fake — save/read/replace/delete/missing/inaccessible), plus the real `SecurityKeychainAccess` (`kSecClassGenericPassword`, service `systems.paperweight.modebi.rdp`, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`) wrapped in `#if canImport(Security)` since Security doesn't exist on Linux. 6 new tests, red-then-green on Linux; the real Keychain path is cross-compile-sanity-checked only, never exercised against an actual device Keychain.

**What this does NOT prove, to avoid false green:** `xcodegen generate` and `xcodebuild` have not run even once this session (no `xcodegen`/`xcodebuild` on this machine) — the `project.yml` package wiring is unverified beyond manual inspection. No FreeRDP/ObjC++ bridge code changed or was touched. No physical-device interaction happened (the connected iPhone was only ever queried via `xtool devices`, never installed to). Phase 0 Task 0.2 (pinned FreeRDP reproduction) is still exactly as blocked as the entry below describes. Tasks 1.1-1.5 and 2.3-2.6 are untouched. Do not mark any phase closed from this entry alone — resume on t640 (or revisit the cross-compile spike deliberately) before claiming device-level behavior.

### 2026-10-14 Phase 0 evidence guard and pinned-patch staging (reproduction BLOCKED)

- `a30a1ba` reconciled the historical signed iPhone 14 NLA+GFX/connect, click, type, End evidence without claiming a fresh device run. `75f2849` hardened the read-only checker: conflicting markers and fenced examples no longer promote proof. Seven checker tests and the structural validator pass on Linux; rotation and reconnect remain untested.
- `bab1102` staged a pinned 11-file FreeRDP patch and a clean-checkout guard with six passing local tests. The separate t640 clone at `~/freerdp-ios-spike/FreeRDP-task02-clean` passed clone, patch, and unsigned OS64 CMake configure. The first framework build stopped with a t640 freeze. After reboot, Bud approved one single-job replay; an early snapshot showed `xcodebuild -license status`, then fresh SSH timed out during banner exchange while ping still worked. The **local SSH session** was stopped, but the remote build continued until separately terminated (below). No framework/app build pass or fresh device check is claimed. See `docs/rdp-spike.md` Task 0.2 table and `~/freerdp-ios-spike/task02-logs/`.
- **Next gate:** the orphaned build was found still running on the t640 after local SSH cancellation; its nested OpenSSL script ran unbounded `make -j build_sw` despite outer `xcodebuild -jobs 1`, spawning many clang processes and load average above 80. Verified build process groups were stopped, after which SSH recovered and no clang processes remained. A revised 12-path patch bounds OpenSSL `make -j1`, the runbook fails closed on unbounded generated scripts, and `project.yml` now targets a **new, not-yet-created** `FreeRDP-task02-bounded` clone. Obtain Bud's approval before any further heavy build; then capture clean framework, XcodeGen, and unsigned Modebi build exit codes. No build pass is claimed. The certificate audit also found normal runtime still chooses unverified trust and the upstream callback has a global accept-all path; Task 1.2 remains a security stop gate. Do not mark Phases 0–2 closed.

### 2026-10-14 Companion bridge scaffold started after RDP runtime proof

- Started the next MVP phase now that the GRD/iFreeRDP runtime spike has real device proof.
- Added a Rust host companion workspace under `host/`:
  - `host/Cargo.toml`
  - `host/modebid/Cargo.toml`
  - `host/modebid/src/main.rs`
  - `host/modebid/src/auth.rs`
  - `host/modebid/src/apps.rs`
  - `host/modebi-cli/Cargo.toml`
  - `host/modebi-cli/src/main.rs`
- Added the first `modebid` HTTP surface:
  - public `GET /v1/health`;
  - bearer-token protected `GET /v1/capabilities`;
  - bearer-token protected `GET /v1/apps`;
  - localhost bind by default via `MODEBID_BIND` fallback `127.0.0.1:8765`;
  - temporary developer-token path via `MODEBI_DEV_TOKEN` and `modebi pair` until the real expiring pairing-code store lands.
- Added conservative `.desktop` app discovery for the native Home-grid path. It reads `/usr/share/applications` plus `~/.local/share/applications`, returns typed app metadata, and ignores hidden, `NoDisplay`, and terminal-only entries for MVP safety.
- Added `shared/api/modebi-openapi.yaml` with the companion contract for health, capabilities, apps, planned launch, files, terminal, and session endpoints.
- Updated `docs/architecture.md`, `docs/security.md`, and `scripts/validate_structure.py` so the new host boundary is part of the repo contract.
- Local Linux validation after the changes:

```text
python3 scripts/validate_structure.py -> VALIDATION_OK warnings=0
python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
TOML_OK files=3
OPENAPI_PATHS /v1/apps,/v1/apps/{id}/launch,/v1/capabilities,/v1/files,/v1/files/read,/v1/files/write,/v1/health,/v1/session/disconnect,/v1/session/terminate,/v1/terminal/sessions,/v1/terminal/sessions/{id}/stream
DESKTOP_FIXTURE_STATIC_OK
```

- Rust compile/test validation is still pending on a host with Cargo installed. This Linux workstation currently returns:

```text
cd host && cargo test -> cargo: command not found
```

### 2026-10-13 GRD connect runbook integrated; local gates pass; t640 currently unreachable

- Pulled the `claude/project-onboarding-lu93l9` branch into local `main`, bringing in the GRD/GFX diagnostics plan and code changes:
  - `docs/next-step-grd-connect.md`
  - `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPLauncher.m`
  - `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPDiagnosticSessionViewController.m`
- Kept the functional fix from the runbook: Modebi now sets `perf_gfx=YES` so iFreeRDP advertises the Graphics Pipeline required by GNOME Remote Desktop. `perf_h264` remains off.
- Hardened the new diagnostic code before Mac compilation by changing `ModebiSettingPresence` to accept `size_t` instead of the less-portable `FreeRDP_Settings_Keys_String`, and by casting negotiation log values to match their format specifiers.
- Updated the in-app helper text to match the GRD finding: use `NLA` first, `Automatic` as fallback; GRD rejects raw `TLS`/`RDP` modes.
- Verified current potna-side prerequisites without recording secrets: `grdctl` reports RDP enabled with credential auth, `ss` shows `gnome-remote-desktop` listening on `*:3390`, and Tailscale shows `potna` plus `iphone-14` active/direct.
- Local Linux validation after the changes:

```text
python3 scripts/validate_structure.py -> VALIDATION_OK warnings=0
python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

- Initial remote t640 validation was blocked while both known Mac paths were unreachable from potna; after the Mac came back, direct-link SSH worked at `192.168.77.2`.
- Synced `/home/bud/modebi/` to `/Users/bud-diaz/modebi/` with `.git/`, generated Xcode project, and build output excluded. Removed stale `apps/ios/Modebi.xcodeproj` before validation.
- t640/macOS preflight:

```text
ssh bud-diaz@192.168.77.2 -> REMOTE_OK host=buds-MacBook-Pro.local mac=15.7.9
/usr/bin/python3 scripts/validate_structure.py -> VALIDATION_OK warnings=1 (PyYAML unavailable; textual project.yml check)
/usr/bin/python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
WITH_INTERNAL_MD4=ON
WITH_INTERNAL_RC4=ON
CHANNEL_RDPGFX_CLIENT=ON
```

- First signed Xcode build attempt from Terminal.app failed because `DEVELOPMENT_TEAM` was empty in generated project settings. Fixed source by setting team `6PA43G2WVX` in `apps/ios/project.yml` and `apps/ios/Config/Base.xcconfig`, then re-synced.
- Signed device build from Terminal.app passed:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-gfx-diagnostics-build-install.log
START:Tue Oct 13 20:35:07 CDT 2026
Signing Identity: "Apple Development: Cejaurrie Roberts (P26D4P49HS)"
Provisioning Profile: "iOS Team Provisioning Profile: *"
** BUILD SUCCEEDED **
XCODEBUILD_EXIT:0
END:Tue Oct 13 20:45:11 CDT 2026
```

- Install was initially blocked because CoreDevice saw the iPhone as unavailable. After the phone was plugged in/unlocked, install and launch succeeded:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-gfx-diagnostics-install-retry.log
START:Tue Oct 13 21:18:29 CDT 2026
DEVICES_BEFORE: CJ’s iPhone (2) ... D06B2531-DB9A-56C5-9264-B81F4935BFE5 ... available (paired)
App installed: bundleID systems.paperweight.modebi
INSTALL_EXIT:0
Launched application with systems.paperweight.modebi bundle identifier.
LAUNCH_EXIT:0
END:Tue Oct 13 21:18:55 CDT 2026
```

- Ran the scripted NLA autolaunch against potna GRD `100.114.196.114:3390` using the GRD credentials from `grdctl` without recording them. This passed the key runbook success condition: `sessionDidConnect` followed by `needsRedraw`.

```text
/Users/bud-diaz/modebi/apps/ios/modebi-gfx-diagnostics-autolaunch-nla.log
/Users/bud-diaz/modebi/apps/ios/ModebiRDPDebug-gfx-nla.log
[ModebiRDPDebug] negotiation port=3390 sec(rdp=0 tls=0 nla=1 ext=0) gfx=1 nsc=0 rfx=0 user=set domain=empty password=set
[ModebiRDPDebug] sessionDidConnect
[ModebiRDPDebug] needsRedraw rect={{0, 0}, {3840, 2160}}
[ModebiRDPDebug] needsRedraw rect={{2048, 960}, {64, 1088}}
```

- User then verified that pointer movement works, but click/select did not work, so keyboard input could not be selected/tested. The embedded iFreeRDP session also had no obvious close/end control in Modebi.
- Added Modebi overlay controls in `ModebiFreeRDPDiagnosticSessionViewController`:
  - `Keyboard` button calls upstream `toggleKeyboard:` and logs `overlayKeyboardButtonTapped`.
  - `End` button calls upstream `disconnectSession:`, dismisses the modal, and logs `overlayEndButtonTapped`.
- Patched the external t640 FreeRDP checkout at `/Users/bud-diaz/freerdp-ios-spike/FreeRDP/client/iOS/Controllers/RDPSessionViewController.m` so primary mouse/trackpad clicks have an explicit indirect-pointer tap recognizer:
  - direct touches stay on the original `singleTapRecognizer` via `UITouchTypeDirect`;
  - a new `primaryPointerTapRecognizer` uses `UIEventButtonMaskPrimary` and `UITouchTypeIndirectPointer`, then calls `handleSingleTap:`.
- Re-synced Modebi to the t640 and rebuilt using the previous `build/gfx-device` DerivedData path to avoid repeating the slow full xib path. Build/install passed; launch was blocked only because the phone locked before the launch step:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-input-fix-incremental-install.log
START:Tue Oct 13 21:38:17 CDT 2026
XCODEBUILD_EXIT:0
DEVICES: CJ’s iPhone (2) ... available (paired)
App installed: bundleID systems.paperweight.modebi
INSTALL_EXIT:0
ERROR: Unable to launch systems.paperweight.modebi because the device was not, or could not be, unlocked.
LAUNCH_EXIT:1
END:Tue Oct 13 21:46:26 CDT 2026
```

- Final manual validation passed on the physical iPhone: Modebi connected to potna/GRD with `NLA`, click/select works, keyboard input works, and `End` closes/disconnects the session. The GRD/iFreeRDP spike is feasible for NLA+GFX with the current input/cleanup fixes.

### 2026-10-13 negotiation analysis vs GNOME Remote Desktop: two concrete causes for `reason=128`

This analysis compared upstream iFreeRDP at FreeRDP `d66f15c` with the current `gnome-remote-desktop` source (`src/grd-session-rdp.c`). The follow-up local integration pass above has been run; device validation is still pending.

1. **GRD requires the Graphics Pipeline, and Modebi did not advertise it.**
   - GRD's post-connect check refuses clients without GFX: `"[RDP] Client did not advertise support for the Graphics Pipeline, closing connection"`.
   - Modebi passed `perf_gfx=NO`. That makes `RDPSession initWithBookmark:` emit `/nsc` and no `/gfx`.
   - The server drops the connection during activation, which is still inside `freerdp_connect`, so iFreeRDP reports `MF_EXIT_CONN_FAILED=128`. RDM advertises GFX by default.
   - **Fixed in Modebi:** `ModebiFreeRDPLauncher.m` now sets `perf_gfx=YES`, which emits plain `/gfx`. `perf_h264` (`/gfx:AVC444`) stays off.
2. **GRD is NLA-only.**
   - GRD sets `RdpSecurity=FALSE`, `TlsSecurity=FALSE` and `NlaSecurity=TRUE`. The `TLS` and `RDP` security modes can never work against GRD; test `NLA` and `Automatic` only.
   - iOS has no Kerberos, so NLA falls back to NTLM, which needs MD4/RC4.
   - *Correction:* `client/iOS/cmake/ExternalFreeRDP.cmake` already builds FreeRDP with `WITH_INTERNAL_MD4=ON` and `WITH_INTERNAL_RC4=ON`, so the `OpenSSL LEGACY provider failed to load` warning is probably harmless and a rebuild is unlikely to be needed. Verify this with step 2 of `docs/next-step-grd-connect.md`.
3. **GRD credentials are separate from the Ubuntu login.** They are set with `grdctl rdp set-credentials` (or in GNOME Settings → Remote Desktop). Modebi must send the same username and password RDM uses.

Diagnostics added to `ModebiFreeRDPDiagnosticSessionViewController.m`. These have not been compiled yet:
- On `sessionWillConnect` and `didFailToConnect` it logs the negotiation settings: port, the RDP/TLS/NLA/EXT security flags, gfx/nsc/rfx, and whether username, domain and password are set. Values are never logged.
- On failure it logs `freerdp_get_last_error` (code, name and description). This uses an `RDPSession` category that reads the protected `_freerdp` ivar.
- The on-screen failure text now shows the real FreeRDP error instead of the Tailscale hint.

**Next device test:** build and install, then connect to potna `:3390` with Security=`NLA`, then `Automatic`. Pull `Documents/ModebiRDPDebug.log`.
- Full runbook and decision table: `docs/next-step-grd-connect.md`.

### Modebi launcher bridge — installed on iPhone; runtime reaches iFreeRDP session path

- Added the first real Modebi → iFreeRDP UIKit launcher bridge:
  - `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPLauncher.h`
  - `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPLauncher.m`
  - `apps/ios/Modebi/RDP/ModebiFreeRDPSessionLauncher.swift`
- `ModebiFreeRDPLauncher` maps `FreeRDPBookmarkDraft` fields into upstream iFreeRDP `ConnectionParams`/`ComputerBookmark`, creates `RDPSession`, and presents `RDPSessionViewController` from the SwiftUI shell.
- `ModebiAppState` now wires `ConnectionCoordinator` to `FreeRDPAdapter` + `ModebiFreeRDPSessionLauncher` for app runtime instead of the fake client.
- Added `MODEBI_RDP_AUTOLAUNCH_*` runtime-smoke environment support in `RootView` so `devicectl` launches can exercise the bridge without typing into the phone.
- Updated `apps/ios/project.yml` to wire the Swift/Objective-C bridging header, include the minimal upstream iFreeRDP Objective-C sources/resources, and link staged FreeRDP/iFreeRDP frameworks from the external t640 checkout.
- Kept FreeRDP external under `/Users/bud-diaz/freerdp-ios-spike/FreeRDP`; did not vendor it into Modebi.
- External checkout patch notes from this pass:
  - retained the earlier nil-session guard/log patch in `BookmarkListController.m`/`RDPSession.m`;
  - added small Objective-C++ compatibility casts in the external iFreeRDP files so Modebi can include those sources directly;
  - disabled Modebi-generated `/gfx:AVC444` for the smoke run after FreeRDP rejected that flag in the embedded path.
- Local validation after bridge updates:

```text
python3 scripts/validate_structure.py -> VALIDATION_OK warnings=0
python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

- t640 no-sign bridge build passed:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-launcher-autolaunch-nosign-build.log
START:Mon Oct 12 15:18:54 CDT 2026
XCODEBUILD_EXIT:0
END:Mon Oct 12 15:21:38 CDT 2026
```

- t640 GUI signed build/install on connected iPhone 14 passed:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-launcher-autolaunch-gui-build-install.log
START:Mon Oct 12 15:24:07 CDT 2026
XCODEBUILD_EXIT:0
App installed: bundleID systems.paperweight.modebi
installationURL: file:///private/var/containers/Bundle/Application/6E48BEB8-E24E-45BF-90F8-4BFADCA478F4/Modebi.app/
INSTALL_EXIT:0
END:Mon Oct 12 15:24:20 CDT 2026
```

- Device runtime smoke with `MODEBI_RDP_AUTOLAUNCH_HOST=127.0.0.1` reached the iFreeRDP session path without crashing:

```text
Launched application with systems.paperweight.modebi bundle identifier.
[ModebiRDPSpike] Autolaunch requested host=127.0.0.1 port=3389
[ModebiRDPSpike] Swift launcher presenting iFreeRDP session host=127.0.0.1 port=3389
[ModebiRDPSpike] ObjC launcher building ComputerBookmark host=127.0.0.1 port=3389
[WARN][com.freerdp.settings] [experimental] enabled GlyphSupportLevel GLYPH_SUPPORT_FULL...
[WARN][com.winpr.utils.ssl] OpenSSL LEGACY provider failed to load, no md4 support available!
[WARN][com.freerdp.core.nego] This build does not support AAD security, disabling.
process list: /private/var/containers/Bundle/Application/6E48BEB8-E24E-45BF-90F8-4BFADCA478F4/Modebi.app/Modebi
```

- Honest status: launcher/install/runtime-smoke proof passed, but real Ubuntu render/control is still not proven because the smoke target was localhost with no RDP server.

### 2026-10-13 black-screen diagnostic evidence

- User reproduced a black screen after submitting credentials to a `100.x.x.x:3390` target. The `100.x.x.x` range strongly suggests a Tailscale endpoint; the iPhone must have Tailscale VPN active and be on the same tailnet for that address to be reachable.
- Added `ModebiFreeRDPDiagnosticSessionViewController` as a small subclass of upstream `RDPSessionViewController` to record RDP lifecycle events into `Documents/ModebiRDPDebug.log` and show a debug overlay on top of the session view.
- Installed overlay diagnostic build on the physical iPhone:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-overlay-diagnostic-gui-build-install.log
START:Tue Oct 13 12:59:19 CDT 2026
XCODEBUILD_EXIT:0
App installed: bundleID systems.paperweight.modebi
installationURL: file:///private/var/containers/Bundle/Application/55862DDA-2B9A-4D41-909F-56E3B6AE48CC/Modebi.app/
INSTALL_EXIT:0
END:Tue Oct 13 13:16:59 CDT 2026
```

- Pulled `Documents/ModebiRDPDebug.log` from the app container after the black-screen repro:

```text
[ModebiRDPDebug] overlayReady file=Documents/ModebiRDPDebug.log
[ModebiRDPDebug] sessionWillConnect
[ModebiRDPDebug] willConnect desktop=1280x720 depth=32 bitmap=0x0 bytesPerRow=0 data=no
[ModebiRDPDebug] didFailToConnect reason=128
[ModebiRDPDebug] didFailToConnect desktop=1280x720 depth=32 bitmap=0x0 bytesPerRow=0 data=no
```

- FreeRDP/iFreeRDP mapping from upstream `client/iOS/FreeRDP/ios_freerdp.h`:

```text
MF_EXIT_CONN_FAILED = 128
MF_EXIT_CONN_CANCELED = 129
MF_EXIT_LOGON_TIMEOUT = 130
```

- Root-cause boundary: this is **not yet a framebuffer/rendering black-frame bug**. `sessionDidConnect` never fires, no bitmap is created, and no redraw events arrive. The session view is presented, then `freerdp_connect(instance)` fails before login/render. Most likely causes now are network reachability to the `100.x.x.x:3390` Tailscale target from the iPhone, wrong host/port, target RDP service unavailable, or credentials/security negotiation failure before connection completion.
- Added a visible-error patch so `MF_EXIT_CONN_FAILED=128` shows a user-facing message instead of a black screen. Local validation passed afterward:

```text
VALIDATION_OK warnings=0
FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

- The visible-error build compiled on the t640 but did not install because the iPhone became unavailable to CoreDevice:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-visible-error-gui-build-install.log
START:Tue Oct 13 13:23:00 CDT 2026
XCODEBUILD_EXIT:0
ERROR: CoreDeviceService was unable to locate a device matching the requested device identifier.
INSTALL_EXIT:1
END:Tue Oct 13 13:27:06 CDT 2026
xcrun devicectl list devices -> CJ's iPhone (2) ... unavailable
```

- User then confirmed RDM on the same iPhone connects to `potna` successfully over Tailscale. That means the general iPhone→Tailscale→host RDP path is viable, so Modebi/iFreeRDP should be compared against RDM's connection/security settings rather than assuming network outage.
- Confirmed live on `potna` that Tailscale and the target RDP service are up:

```text
HOSTNAME=potna
DATE=2026-10-13T16:07:06-05:00
tailscaled.service: active, enabled
Status: Connected; bud-diaz@github; 100.114.196.114 fd7a:115c:a1e0::ad34:c473

tailscale status --self: potna linux present on tailnet
tailscale status: iphone-14 iOS visible/idle on tailnet
tailscale ping iphone-14: pong via DERP(ord), then pong via direct IPv6 path

ss -ltnp:
LISTEN *:3390 users:(("gnome-remote-de",pid=21090,fd=19))
LISTEN *:3389
```

- Therefore the current `didFailToConnect reason=128` repro is **not** explained by Tailscale being down on potna, potna being absent from the tailnet, the iPhone being absent from the tailnet, or potna not listening on `3390`. Continue treating the failure as Modebi/iFreeRDP-specific connection negotiation/certificate/auth/security-mode behavior versus RDM.
- Added an explicit Modebi security selector and wired it through Swift → Objective-C → iFreeRDP bookmark params:
  - `Automatic` = upstream iFreeRDP default (`security=0`)
  - `RDP` = `/sec:RDP` (`security=1`)
  - `TLS` = `/sec:TLS` (`security=2`)
  - `NLA` = `/sec:NLA` (`security=3`)
  - Added `MODEBI_RDP_AUTOLAUNCH_SECURITY` for scripted runs.
- Security-mode build installed on the physical iPhone:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-security-modes-device-retry.log
START:Tue Oct 13 14:57:13 CDT 2026
DEVICES_BEFORE: CJ's iPhone (2) ... available (paired)
XCODEBUILD_EXIT:0
App installed: bundleID systems.paperweight.modebi
installationURL: file:///private/var/containers/Bundle/Application/173DAE2D-970A-4C86-B1C3-854E5E6A69F8/Modebi.app/
INSTALL_EXIT:0
END:Tue Oct 13 15:04:17 CDT 2026
```

- Remote launch immediately after install was denied because the iPhone was locked:

```text
Unable to launch systems.paperweight.modebi because the device was not, or could not be, unlocked.
```

- Next verification (superseded by the 2026-10-13 negotiation analysis above): unlock the iPhone, open Modebi manually, connect to `[REDACTED]:3390`, and test Security modes `NLA` then `Automatic`. GRD rejects `TLS` and `RDP` by design.

### Modebi-side FreeRDP adapter seam started — local structural gate PASS

- Added a non-vendored Modebi adapter seam for the next iFreeRDP bridge:
  - `apps/ios/Modebi/RDP/FreeRDPBookmarkDraft.swift`
  - `apps/ios/Modebi/RDP/FreeRDPAdapter.swift`
- The adapter implements `RDPClient`, builds a transport-neutral bookmark/session draft from `RDPConnectionProfile`, fails closed while no real iFreeRDP launcher is linked, and keeps certificate policy explicit (`prompt`, pinned SHA-256, or spike-only unverified mode).
- Extended `apps/ios/ModebiTests/RDPClientContractTests.swift` with contract coverage for bookmark draft creation and engine-unavailable fail-closed behavior.
- Updated `scripts/validate_structure.py` so the local structural gate now checks the FreeRDP adapter seam.
- Remote t640 status initially: ICMP ping to `192.168.77.2` passed, but SSH probe timed out during banner exchange. After Bud booted macOS on the t640, direct-link SSH worked and the seam was synced/built there.
- t640 validation after sync:
  - `/usr/bin/python3 scripts/validate_structure.py` passed with `VALIDATION_OK warnings=1` (`PyYAML unavailable`, so textual YAML checks only on macOS).
  - `/usr/bin/python3 scripts/validate_freerdp_spike.py` passed with `FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven`.
  - `xcodegen generate` recreated `Modebi.xcodeproj`.
  - `xcodebuild -list -project Modebi.xcodeproj` listed `Modebi` and `ModebiTests` targets/scheme.
  - Unsigned generic iPhoneOS build passed over SSH with `CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO`; log: `/Users/bud-diaz/modebi/apps/ios/modebi-adapter-iphoneos-nosign-build-quiet.log`, `XCODEBUILD_EXIT:0`.
  - Generic iOS Simulator `build-for-testing` passed; log: `/Users/bud-diaz/modebi/apps/ios/modebi-adapter-build-for-testing-quiet.log`, `XCODEBUILD_EXIT:0`.

### Phase 2 RDP engine spike — FreeRDP buildability validated, render/control still open

- Selected upstream FreeRDP/iFreeRDP iOS client as the first real RDP engine candidate.
- Bootstrapped the t640 over direct Ethernet `192.168.77.2` with user-local tools required for the FreeRDP iOS build:
  - CMake `4.4.4` under `~/.local/opt/cmake-4.4.4-macos-universal`
  - `pkgconf`/`pkg-config` `3.0.8` under `~/.local/bin`
- Cloned upstream FreeRDP to `/Users/bud-diaz/freerdp-ios-spike/FreeRDP` at commit `d66f15c`.
- Applied a local spike-only FreeRDP patch in the external checkout: `client/iOS/cmake/ExternalDeps.cmake` needs `include(ExternalProject)` before `ExternalProject_Add` under CMake 4.4.4.
- Validated the real iFreeRDP iOS build path on the t640:
  - x86_64 iOS Simulator app: **PASS** with `** BUILD SUCCEEDED **` and `Debug-iphonesimulator/iFreeRDP.app`.
  - unsigned arm64 iPhoneOS app: **PASS** with `Debug-iphoneos/iFreeRDP.app/iFreeRDP: Mach-O 64-bit executable arm64`.
- Evidence is recorded in `docs/rdp-spike.md`.
- Added repeatable runbook/script:
  - `scripts/t640/stage-freerdp-ios-spike-runbook.py`
  - `scripts/validate_freerdp_spike.py`
- Local validation currently passes:

```bash
python3 scripts/validate_structure.py
python3 scripts/validate_freerdp_spike.py
```

```text
VALIDATION_OK warnings=0
FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

Current honest status: FreeRDP/iFreeRDP is buildable for simulator and unsigned arm64 iPhoneOS on the t640. This still is **not** a real RDP render/control proof: no RDP server was connected, no screen was rendered, and no input was tested yet. Next meaningful step is a narrow Modebi adapter spike behind `RDPClient`, then a signed install/launch/connection test from the Mac console session.

### Phase 0 foundation

- Created repo README and architecture/security/test docs.
- Created host compatibility matrix.
- Created RDP spike tracking doc.
- Created t640 iOS build runbook.
- Created Linux-safe XcodeGen SwiftUI scaffold.
- Created structural validation script: `scripts/validate_structure.py`.

### Phase 1 RDP POC scaffold

- Added initial RDP boundary:
  - `apps/ios/Modebi/RDP/RDPModels.swift`
  - `apps/ios/Modebi/RDP/RDPClient.swift`
  - `apps/ios/Modebi/RDP/FakeRDPClient.swift`
  - `apps/ios/ModebiTests/RDPClientContractTests.swift`
- Added minimal Desktop surface and input controls:
  - `apps/ios/Modebi/Features/Desktop/DesktopView.swift`
  - `apps/ios/Modebi/Features/Desktop/DesktopToolbar.swift`
  - `apps/ios/Modebi/Features/Desktop/InputMode.swift`
- Added connection lifecycle coordinator:
  - `apps/ios/Modebi/Services/ConnectionCoordinator.swift`
  - `apps/ios/ModebiTests/ConnectionCoordinatorTests.swift`
- Updated `ModebiAppState` to hold `inputMode` and `connectionCoordinator`.
- Added t640 RDP adapter/test runbook:
  - `scripts/t640/stage-rdp-spike-runbook.py`
- Updated `docs/rdp-spike.md` with Phase 1 scaffold evidence and t640 validation evidence.

## Mac/iPhone validation performed on 2026-10-12

Target reached over direct Ethernet fallback:

- t640 direct IP: `192.168.77.2`
- Remote host: `buds-MacBook-Pro.local`
- macOS: `15.7.9 (24G830)`
- Xcode: `26.3` build `17C529`
- Swift: `6.2.4`
- XcodeGen: installed user-local as `~/.local/bin/xcodegen`, version `2.46.0`
- Connected device: `CJ’s iPhone (2)`, iPhone 14 (`iPhone14,7`)
- Xcode destination ID: `00008110-000974400A23A01E`
- devicectl/CoreDevice ID: `D06B2531-DB9A-56C5-9264-B81F4935BFE5`
- Signing team: `6PA43G2WVX`, same Apple team used by Paper Holster

LAN IP `10.0.0.141` was unreachable; direct Ethernet worked.

### Successful commands/gates

```bash
rsync /home/bud/modebi/ bud-diaz@192.168.77.2:~/modebi/
cd ~/modebi/apps/ios
~/.local/bin/xcodegen generate
xcodebuild -list -project Modebi.xcodeproj
```

Observed output included:

```text
Created project at /Users/bud-diaz/modebi/apps/ios/Modebi.xcodeproj
Information about project "Modebi":
    Targets:
        Modebi
        ModebiTests
    Schemes:
        Modebi
```

### Desktop command staged on the Mac

The final device validation command is staged here:

```text
/Users/bud-diaz/Desktop/Run Modebi iPhone 14 Xcode Test.command
```

It writes its log here:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-iphone14-xcodebuild-test.log
```

### Issues found and fixed during Mac/iPhone validation

1. Test target lacked Info.plist generation.
   - Fixed in `apps/ios/project.yml` with `GENERATE_INFOPLIST_FILE: YES` and `PRODUCT_BUNDLE_IDENTIFIER: systems.paperweight.modebi.tests`.
2. Asset catalog expected missing `AppIcon` set.
   - Fixed in `apps/ios/project.yml` with `ASSETCATALOG_COMPILER_APPICON_NAME: ""` until a real app icon set exists.
3. Swift 6 actor isolation rejected main-actor `ConnectionCoordinator` initialization from `ModebiAppState`.
   - Fixed by marking `ModebiAppState` as `@MainActor`.
4. Swift 6 sendability rejected calls through non-Sendable `any RDPClient`.
   - Fixed by marking `RDPClient` as `@MainActor`.
5. Swift Testing macro expansion accessed main-actor fake client state from a nonisolated test type.
   - Fixed by marking `RDPClientContractTests` as `@MainActor`.
6. First iPhone command used the devicectl/CoreDevice ID, which `xcodebuild` rejected.
   - Fixed command file to use Xcode destination ID `00008110-000974400A23A01E`.
7. First iPhone install attempt failed with `MissingBundleExecutable` because the hand-written app `Info.plist` lacked executable/package metadata.
   - Fixed in `apps/ios/Modebi/Info.plist` with `CFBundleExecutable=$(EXECUTABLE_NAME)` and `CFBundlePackageType=$(PRODUCT_BUNDLE_PACKAGE_TYPE)`.

### Latest device test result: PASS

Latest checked log:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-iphone14-xcodebuild-test.log
```

The device build/test succeeded on the connected iPhone 14.

Key evidence:

```text
CodeSign /Users/bud-diaz/modebi/apps/ios/build/device/Build/Products/Debug-iphoneos/Modebi.app
Signing Identity: "Apple Development: Cejaurrie Roberts (P26D4P49HS)"
Provisioning Profile: "iOS Team Provisioning Profile: *"
```

```text
Test run with 5 tests in 2 suites passed after 0.001 seconds.
** TEST SUCCEEDED **
```

The five passing Swift Testing tests were:

- `ConnectionCoordinatorTests.connectMovesThroughConnectedState()`
- `ConnectionCoordinatorTests.foregroundReconnectsAfterTransientFailure()`
- `ConnectionCoordinatorTests.forceDisconnectClearsUserIntent()`
- `RDPClientContractTests.fakeClientConnectsAndDisconnects()`
- `RDPClientContractTests.fakeClientRecordsKeyboardShortcutsAndResizeRequests()`

Result bundle:

```text
/Users/bud-diaz/modebi/apps/ios/build/device/Logs/Test/Test-Modebi-2026.10.12_04-06-07--0500.xcresult
```

## Latest local and t640 validation evidence

Commands run from `/home/bud/modebi` after the Modebi-side FreeRDP adapter seam was added:

```bash
python3 scripts/validate_structure.py
python3 scripts/validate_freerdp_spike.py
```

Output:

```text
VALIDATION_OK warnings=0
FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

Remote direct-link/t640 validation after Bud booted macOS:

```text
ssh bud-diaz@192.168.77.2: REMOTE_OK, host buds-MacBook-Pro.local, macOS 15.7.9
rsync --delete /home/bud/modebi/ -> /Users/bud-diaz/modebi/
/usr/bin/python3 scripts/validate_structure.py -> VALIDATION_OK warnings=1
/usr/bin/python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
xcodegen generate -> Created project at /Users/bud-diaz/modebi/apps/ios/Modebi.xcodeproj
xcodebuild -list -project Modebi.xcodeproj -> targets Modebi, ModebiTests; scheme Modebi
xcodebuild -quiet -project Modebi.xcodeproj -scheme Modebi -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath build/iphoneos-nosign-quiet CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build -> XCODEBUILD_EXIT:0
xcodebuild -quiet -project Modebi.xcodeproj -scheme Modebi -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath build/sim-testing-quiet build-for-testing -> XCODEBUILD_EXIT:0
```

Remote log paths:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-adapter-iphoneos-nosign-build-quiet.log
/Users/bud-diaz/modebi/apps/ios/modebi-adapter-build-for-testing-quiet.log
```

## Important constraints

This Linux workstation currently does not have these build tools installed:

- `swift`
- `xcodebuild`
- `xcodegen`
- `cargo`

So local verification is structural only. Do not claim iOS compilation from this Linux machine.

For future iOS build/signing, sync to the t640 Hackintosh and run build commands from Terminal.app in the GUI console session when possible. Codesigning depends on the GUI-unlocked Local Items keychain. See:

- `docs/ios-device-build.md`
- `/home/bud/t640-hackintosh/HANDOFF.md`
- `/home/bud/t640-hackintosh/paper-holster-release-build.md`

## Next work and Open blockers (superseded)

Everything in this section as originally written (Rust companion not started,
dev-token pairing, no `.deb`, "cargo not installed") describes the state as of
roughly 2026-10-12/13, before Phase 3 (Rust companion), Phase 4 (iOS
integration), and Phase 5 (`.deb` packaging) were all built and verified. See
`docs/host-compatibility-matrix.md` for the dated evidence trail and the
2026-10-16 entries below for the current state. Left unedited above for
historical continuity; do not treat it as current.

## 2026-10-16 — Phase 5 closed: real `.deb` install on potna

This agent is running directly on potna (confirmed via `hostname`). Audited
the repo against `docs/2026-10-12_003519-modebi-mvp-implementation-plan.md`
end to end first; found Phases 0-4 solidly done and device-verified, Phase 5
one step short (`.deb` built/inspected but never actually `apt install`ed —
the running `modebid` was a hand-rolled `systemctl --user` dev unit), Phase 6
essentially unstarted (`scripts/ubuntu/verify-rdp.sh` never written, no
consolidated Task 6.2 journey record, no Task 6.3 dogfood doc).

Closed Phase 5 Task 5.1 with Bud:
- Built `modebi-host_0.1.0_amd64.deb` from `host/packaging/debian/*` (same
  recipe as `scripts/ubuntu/setup-test-host.sh`), staged
  `~/Desktop/install-modebi-host.sh` for Bud to run the one privileged step
  himself (`sudo apt-get install`).
- Bud ran it. `dpkg -s modebi-host` → installed; `systemctl --global
  is-enabled modebid` → enabled.
- Found and fixed two real bugs in the dev→real transition (full account in
  `docs/host-compatibility-matrix.md`'s matching 2026-10-16 entry): the
  leftover dev unit file at `~/.config/systemd/user/modebid.service` shadowed
  the packaged `/usr/lib/systemd/user/modebid.service` (systemd resolves user
  units from `~/.config` before `/usr/lib`, regardless of `--global enable`);
  and the `MODEBID_BIND`/`MODEBID_PUBLIC_URL` env override only lived in a
  `/run`-based (tmpfs, non-persistent) drop-in, not a persistent
  `~/.config/systemd/user/modebid.service.d/` one.
- After fixing both and restarting: real `/usr/bin/modebid` running, listening
  on `0.0.0.0:8765`, health check OK, `modebi pair` (now resolving to
  `/usr/bin/modebi` after removing the superseded `~/.local/bin` dev copies)
  issuing real one-time codes. Phase 5 is closed.

Moving on to Phase 6 next (see further entries below as they land).

## 2026-10-16 — Phase 6 closed: verify-rdp.sh, full live journey, dogfood verdict

Full account in `docs/host-compatibility-matrix.md`'s matching 2026-10-16
entries and `docs/mvp-dogfood-results.md`. Summary:

- **Task 6.1**: wrote `scripts/ubuntu/verify-rdp.sh`. Found and fixed two bugs
  in the script itself before trusting it (`pgrep -x` silently failing on a
  >15-char process name; `loginctl` session lookup matching the wrong
  session). Confirmed GRD's actually-negotiated port is `3390`, not the
  `3389` `grdctl status` reports as configured -- a second GRD instance
  (uid 980, unrelated) already holds `3389`.
- **Task 6.2**: ran the full 15-step journey live, Bud on his physical
  iPhone, this agent watching potna-side logs after each step. 13 of 15
  steps verified for real in one continuous pass. **Found a real
  regression**: backgrounding the app for 30s and then 60s produced no
  disconnect/reconnect at all (no `"Network or intentional disconnect"` log
  line either time), contradicting the 2026-10-15 matrix entry's claim.
  Ruled out a stale build (reinstalled earlier the same day). The explicit
  Disconnect button, which calls the same underlying `client.disconnect()`,
  worked correctly and produced the expected log line -- so the bug is
  specifically in the `scenePhase == .background` → `handleScenePhase` →
  `suspendForBackground()` path, not RDP disconnect in general. Not
  root-caused yet; needs a follow-up session with time to instrument
  `ConnectionCoordinator`/`RootView`'s scenePhase wiring directly. Also
  resolved two long-standing `TBD` matrix cells with real negative/positive
  results: clipboard confirmed **not working** (phone→remote paste failed
  despite the CLIPRDR channel negotiating at connect time), session type
  confirmed **mirrored** (potna's physical monitor showed the same content
  as the phone).
- **Task 6.3**: immediately after, Bud connected RDM (a generic RDP client)
  to the same potna host and repeated three core tasks through the full
  remote-desktop UI. Result: Modebi took ~1 tap per task (launch an app,
  open Terminal, open Files) vs. RDM's 5-8 taps, with RDM's remote-rendered
  terminal/file-manager text small enough that Bud needed to zoom to read
  it. Decision-gate verdict in `docs/mvp-dogfood-results.md`: **yes,
  obviously easier** for the app-launch and terminal/files workflows the
  gate is about -- proceed, but fix the background-reconnect regression and
  clipboard first.

**Next work**: root-cause the background-reconnect regression (most likely
candidate: instrument whether `RootView`'s `.onChange(of: scenePhase)` Task
is actually completing before the app suspends, vs. getting cancelled
partway through `client.disconnect()`); investigate clipboard (the CLIPRDR
channel negotiates but nothing is forwarded -- check whether `FreeRDPAdapter`
wires `RDPGFX`/`CLIPRDR` callbacks to `UIPasteboard` at all, since this may
simply never have been implemented rather than regressed); 24.04 LTS rows in
the compatibility matrix are still untested, only 26.04 (potna) has real
evidence.

## 2026-10-16 — Background-reconnect regression: root-caused and fixed, pending device verification

Full account in `docs/host-compatibility-matrix.md`'s matching entry.
Summary: two parallel investigations found zero `beginBackgroundTask`/
`expirationHandler` anywhere in the codebase, which is why the `Task`
spawned from `RootView.swift`'s `.onChange(of: scenePhase)` could get
suspended by iOS before ever running `client.disconnect()` -- explaining
both halves of the bug (no disconnect, and therefore no reconnect since
`state` never left `.connected`). Fix: new
`BackgroundDisconnectAssertion.swift` in `ModebiUI`, wired into
`RootView.swift` to begin a background-task assertion synchronously, before
spawning the `Task`. No changes to `ConnectionCoordinator`/`FreeRDPAdapter`
were needed.

Caught one real bug via compile-checking against the actual iOS SDK before
it ever reached a device: `beginBackgroundTask`'s real signature takes an
optional `@MainActor @Sendable` closure, not a plain `@escaping () -> Void`.
`ModebiCore`'s full 80-test suite still passes unmodified (Docker
`swift:6.0-noble`). Rebuilt the app via
`scripts/linux-cross/assemble-modebi-app.sh`; confirmed the new symbols are
linked in. **Not yet verified on a real device** -- `xtool devices` showed
nothing connected this session (Bud wasn't physically at potna). Next
session with the iPhone connected via USB: `xtool install` the rebuilt
`.app`, connect RDP, background for real, and confirm the GRD
`"Network or intentional disconnect"` line now appears promptly instead of
never.

## 2026-10-17 — Three-things plan landed (global profiles, device-adaptive sizing, touch spike); RDPEI touch spike PASSES on real hardware

Plan doc: `docs/2026-10-17_130000-modebi-global-touch-sizing-plan.md`. Three
tracks requested together: make `modebid` work for every profile on the
machine, make the virtual desktop size itself to whichever iPhone connects,
and investigate whether real touch (not just emulated mouse) is possible.
Claude handled Track A and B; Hermes (the user's other agent) handled Track
C in parallel, same working tree. All landed on `main`:

- **Track A** (`c395c33`) — `modebid` ships `MODEBID_BIND=0.0.0.0:8765` by
  default via `/etc/modebi/modebid.env`; `main.rs` detects the host's own
  LAN IPv4 at startup instead of requiring a static `MODEBID_PUBLIC_URL`
  (confirmed via `pairing.rs` that binding `0.0.0.0` without this breaks
  `modebi pair`); new `postrm` for symmetric uninstall; `postinst` warns
  about leftover per-user units shadowing the global one; new
  `/etc/dconf/db/local.d/01-modebi` default (not a lock) for
  `screen-share-mode`. **Not yet installed on potna** — packaging-only,
  pending a real `apt install`/`pair`/`remove` cycle.
- **Track C** (`eda6df1`) — new `host/modebid/src/display.rs` (GRD
  mirror/extend toggle, `/v1/display/mode` route, crash-recovery restore);
  iOS side reads the connected device's real `UIScreen.nativeBounds` at
  connect time (`modebiPhonePixelsForViewSize:` in
  `RDPSessionViewController.mm`) instead of a hardcoded resolution, wires
  the RDP DISP channel for rotation, and adds a Settings toggle gated on
  `capabilities.displayMode`. 90/90 `ModebiCore` tests pass (Docker
  `swift:6.0-noble`), 7/7 new `display.rs` tests pass. **Not yet verified
  on-device either** — compiles and tests pass, no physical confirmation
  yet that phone-mode sizing/rotation actually looks right on a real
  iPhone.
- **Track B** (`073da02`, `c97b263`, `47271de`) — debug-only,
  compile-flag-gated (`MODEBI_RDPEI_SPIKE` in `ios_freerdp.h`) spike:
  real per-finger `touchesBegan/Moved/Ended` capture in `RDPSessionView.mm`,
  forwarded over FreeRDP's RDPEI channel instead of collapsed into the
  existing single-pointer mouse emulation. Scoped to the Linux-cross build
  only; the native tree's copy of the one shared file it touches
  (`RDPSessionViewController.mm`) is kept byte-identical (Track C's own
  `scripts/tests/test_track_c_bridge.py` enforces this) but carries no
  behavior change there, since the spike's compile flag is never defined
  in the native build.

Claude then audited the actual landed code against the plan doc (not just
trusted the diffs) and found + fixed four real issues, all committed:
stale `127.0.0.1`-only comment in `postinst` after Track A changed the
default; `postrm` tracked as mode `644` instead of `755`;
`DisplayError::ActiveClient`/its HTTP 409 mapping existed but was never
actually constructed, so `enable_phone_mode()` would silently drop an
active RDP client instead of refusing (fixed: now checks
`client_connected()` first, mirroring what `recover()` already did; new
test `enable_phone_mode_refuses_while_a_client_is_connected`); and the
Track B/C file-mirroring test regression described below.

### Installed on a real iPhone and ran the RDPEI go/no-go test for real

A physical iPhone ("CJ's iPhone") was connected via USB this session.
Built via `scripts/linux-cross/assemble-modebi-app.sh` (FreeRDP checkout and
Darwin SDK were already provisioned from an earlier session) and installed
with `xtool install`. This is the first time this specific set of changes
(all three tracks plus the audit fixes) ran on real hardware.

First real-device finding: Track B's `panGestureRecognizer` adjustment
alone wasn't enough — `UIScrollView.pinchGestureRecognizer` is a **separate**
built-in recognizer that still claimed every 2-finger touch to zoom the
locally-rendered screenshot. Fixed by disabling it under the same compile
flag. This also broke `test_track_c_bridge.py`'s byte-identical mirror
check for `RDPSessionViewController.mm` (the only file both Track B and
Track C touch) — fixed by mirroring the file into the native tree, which
is safe since `MODEBI_RDPEI_SPIKE` is undefined there regardless.

Second, bigger finding, from live device log capture (`idevicesyslog`):
even after that fix, `touchesBegan:` always reported exactly **one** touch
during a deliberate two-finger pinch. Root cause: `UIView.multipleTouchEnabled`
defaults to `NO` — `RDPSessionView` never opted in, so UIKit only ever
delivered the first finger regardless of how many were physically down.
One-line fix (`setMultipleTouchEnabled:YES` in `awakeFromNib`) resolved it
completely. Neither bug was findable by code review alone; both needed a
real device and live log capture to surface (and WLog_INFO/WARN from the
FreeRDP C side never appeared in `idevicesyslog` at all — had to add
unconditional `NSLog` checkpoints instead to get a real signal).

**Go/no-go result: PASS**, recorded in `docs/host-compatibility-matrix.md`'s
2026-10-17 RDPEI entry. With both fixes in, a live capture shows a sustained
~230ms sequence with two independently-tracked contacts moving in opposite
directions (`externalId=0` and `externalId=1`, a genuine spread/pinch
motion), every `TouchBegin`/`TouchUpdate`/`TouchEnd` call returning
`result=0` from FreeRDP's own RDPEI client API. Independently corroborated
on potna itself: opening a touch-aware web page (Google search results) and
doing ordinary single-finger mouse-drag usage produced unintended page
scrolling — expected, since the spike forwards every direct touch over
RDPEI including normal one-finger pointer use with no logic yet to
distinguish the two, and it's strong evidence GRD/Mutter is turning RDPEI
input into real Wayland touch, not dropping it.

**Next work:**
- Track B Phase 1 (full production implementation) is now in scope: real
  per-finger `UITouch` capture that excludes `UITouchTypeIndirectPointer`,
  distinguishes single-finger pointer use from genuine multi-touch gestures
  (the "random scrolling" side effect needs solving before this ships),
  promotion into the native tree, keeping today's mouse-emulation path as
  fallback. Not started.
- Track A's packaging changes and Track C's device-sizing/rotation need
  the same kind of real on-potna/on-device verification Track B just got —
  neither has been installed/tested on real hardware yet this session.
- Testing so far was all against the mirror/extend session on bud's own
  account; the independent `modebi-phone` remote-login session (port 3389)
  was not retested with the touch spike specifically — no code reason to
  expect a difference (this is a Mutter/GRD capability, not a session-mode
  one), but unconfirmed.
- If picking this up again: `idevicesyslog --no-colors > file 2>&1`,
  backgrounded via the tool's own `run_in_background` (not manual `&`/
  `disown`, which seems to get cleaned up almost immediately in this
  sandbox) — and remember output is fully buffered when redirected to a
  file, so nothing appears until the process actually exits/times out, not
  in real time.

## 2026-10-17 (later) — Saved desktop profiles on Home; Track B Phase 1 (touch promoted from spike to real feature)

Two pieces of work, same session as the entry above.

### Saved desktop profiles

`HostProfileStore` only ever persisted one MVP profile (`load()`/`save(_:)`,
one UserDefaults key). Rewrote it to hold a list plus which one is active
(`Snapshot { profiles, activeProfileID }`, new `v2` defaults key -- old
single-profile data doesn't migrate, resets on upgrade, judged acceptable
given the MVP's current install base). `KeychainCredentialStore` and
`CompanionTokenStore` already keyed everything per-profile `UUID`, so no
changes needed there -- each saved profile's password/companion pairing was
always independent, it was only the profile list itself that was
artificially singular.

`ModebiAppState` gained `savedProfiles: [HostProfile]`, `saveProfile`,
`selectProfile` (ends any current session first, since phone-display state
and companion pairing are tied to whichever profile is active; refreshes
`CompanionCoordinator`'s cached apps/capabilities for the new one if
paired), and `deleteProfile` (promotes another saved profile to active if
the deleted one was active, or clears to the first-run empty state if none
remain). Added `CompanionCoordinator.forgetToken(for:)` -- deletes a
profile's companion token *without* touching the shared
`isPaired`/`hostApps`/`capabilities` state, which reflects whichever
profile is currently active; `unpair(for:)` (which does reset that shared
state) is still correct and used when the *active* profile is the one
being deleted.

`HomeView` gained a new `SavedDesktopsView` section: lists every saved
profile, tap connects with that profile's own saved password (no
retyping), long-press reveals Delete (`.contextMenu`, not `.swipeActions`
-- the latter only works inside a `List`, and this section is a plain
`VStack` matching the rest of Home's card-based layout, not a List).
`HostSetupView` (reused for both first-run onboarding and "Add Desktop"
from Home) now always generates a fresh `UUID` for a new profile instead
of reusing `appState.hostProfile?.id` -- it used to silently edit whichever
profile happened to be active, which broke once more than one could exist
at once.

`scripts/validate_structure.py` had hardcoded needle-checks referencing
the old `completeOnboarding` method and old test function names
(`loadingEmptyStoreReturnsNil`, etc.) -- updated to the new API/test names
alongside the actual code, confirmed `VALIDATION_OK`. Docker
`swift:6.0-noble` `ModebiCore` suite: 91/91 (90 before + a new
`CompanionCoordinator.forgetToken` test). Compiles clean against the real
iOS SDK (`ModebiUI` "Quick path"). **Not yet manually exercised on-device**
beyond confirming the app launches post-install -- adding a second profile,
switching between two, and deleting one haven't been walked through live.

### Track B Phase 1

Promoted the 2026-10-17 RDPEI spike (see the entry above) from a
compile-flag-gated experiment to a permanent feature. Two things made this
smaller than it sounded:

- `MODEBI_RDPEI_SPIKE` only needed to exist in `RDPSessionViewController.mm`
  in the first place -- the other touched files (`ios_freerdp.h`/`.mm`,
  `ios_freerdp_events.mm`, `RDPSessionView.mm`) aren't part of
  `test_track_c_bridge.py`'s native-mirror requirement at all (confirmed by
  reading the test), so they never needed a compatibility gate; their spike
  conditionals were just removed outright. Only `RDPSessionViewController.mm`
  (the one genuinely shared file) now gates on `MODEBI_LINUX_BRIDGE`, same
  as Track C's DISP channel.
- The spike's own known limitation -- "random scrolling," i.e. ordinary
  single-finger mouse-drag phantom-forwarding as RDPEI touch -- turned out
  to need less custom logic than expected. `RDPSessionView` now holds a lone
  finger in `_pendingSingleTouch` and never forwards it; only a second
  concurrent direct touch promotes the gesture to real multi-touch (first
  finger sent retroactively as externalId 0). Checking whether the
  *existing* gesture recognizers would double-fire on a promoted second
  finger turned out to be a non-issue: `mousePanRecognizer` already has
  `maximumNumberOfTouches=1`, `singleTapRecognizer` already requires exactly
  1, `longPressRecognizer` defaults to 1 -- UIKit's own standard
  touch-count-overflow handling fails them cleanly once a second finger
  joins. No `shouldReceiveTouch:` arbitration needed, which is good, because
  an early design for that turned out to be genuinely ordering-ambiguous
  (no documented guarantee whether a gesture recognizer's delegate check or
  the view's own `touchesBegan:` runs first for a brand-new touch).
- Found and fixed a real latent bug while rewriting: `_pendingSingleTouch`
  is a bare `UITouch *` under this file's `-fno-objc-arc`; the original
  spike never held a touch pending this way, so it never needed retain/
  release discipline for it. Added proper retain-on-set-pending,
  release-on-end/cancel, and dealloc cleanup, with the backing array's own
  retain balanced out on promotion.
- Real verification: `swift build --build-system swiftbuild
  --triple arm64-apple-ios` against `ModebiLinuxApp` compiles clean,
  `test_track_c_bridge.py` 2/2, installed via `xtool install` on the same
  physical iPhone used for the spike's go/no-go. **Not yet re-verified
  on-device after this rewrite** -- the forwarding-decision logic changed
  meaningfully (full rewrite, not a tweak), so confirming (a) single-finger
  drag no longer scrolls the browser and (b) genuine two-finger pinch still
  reaches GRD/Mutter needs a fresh on-potna pass before calling this done.
  Still Linux-cross-only, mirror/extend session on bud's own account; the
  `modebi-phone` session (port 3389) and the native tree's actual FreeRDP
  RDPEI capability remain unconfirmed either way.

**Next work:** the on-device re-verification above; walking through
add/switch/delete for saved profiles live; Track A's packaging and Track
C's device-sizing still need their own first on-potna/on-device pass
(carried over from the entry above, still true).

## 2026-10-17 (later still) — Track B Phase 1 verified on-device; Track A/C audited (clean); debug overlay removed

Three pieces this session, following directly from the entry above.

### Track B Phase 1: on-device re-verification closes the open caveat

Bud personally re-ran the exact retest the entry above flagged as
outstanding, live on the connected physical iPhone
(`00008110-000974400A23A01E`), on **both** real sessions: the mirror/extend
session on his own account (port 3390) and the independent `modebi-phone`
remote-login session (port 3389) -- closing the separate, longer-standing
gap (present since the original spike) that the dedicated session had never
been touch-tested at all. **Both confirmed on both sessions:** an ordinary
single-finger drag no longer phantom-forwards as RDPEI touch (no unintended
page-scroll), and a genuine two-finger pinch still promotes correctly and
reaches GRD/Mutter as real multi-touch. Recorded in
`docs/host-compatibility-matrix.md`'s new 2026-10-17 "Track B Phase 1
on-device re-verification: PASS (both sessions)" entry. **Track B Phase 1 is
done.** Still Linux-cross-build-only by design -- the native tree's own
FreeRDP RDPEI capability remains a separate, unevaluated question, since the
native Xcode build never compiles this bridge's touch-forwarding files in
the first place (confirmed below).

### Track A and Track C: audited against `docs/2026-10-17_130000-modebi-global-touch-sizing-plan.md`, both clean

Read every file each track touched against the plan's own itemized
requirements, rather than trusting the prior entries' summaries, and ran the
real verification commands (not just re-read them): `cargo test -p modebid`
(31/31 green across every test file at the time of the audit, via Docker's
`rust:1-slim-bookworm`),
`python3 scripts/validate_structure.py` (`VALIDATION_OK warnings=0`), and
`python3 -m pytest scripts/tests/test_track_c_bridge.py -v` (2/2).

**Track A** (packaging/multi-profile): all 6 of the plan's numbered
requirements are correctly implemented -- `modebid.env`'s `MODEBID_BIND=
0.0.0.0:8765` wired via `EnvironmentFile=-` in `modebid.service`;
`main.rs`'s LAN-IPv4 auto-detect correctly defuses `pairing.rs`'s
`MODEBID_PUBLIC_URL`-required hard error; `postrm` disables globally on
remove/purge and additionally cleans up the env/dconf files and runs
`dconf update` on purge; `postinst` warns (without deleting) about leftover
per-user unit files shadowing the global one; the port-conflict limitation
is documented, not "fixed"; the new `01-modebi` dconf default sets
`screen-share-mode='mirror-primary'` without locking the key, exactly as
Track C's live `gsettings` toggle needs. **One real gap, now closed:**
`detect_lan_ipv4()`/`public_url`'s three-branch fallback logic in
`main.rs` -- the one piece of Track A the plan itself called "a small,
testable addition" -- had zero test coverage. Added a `#[cfg(test)]`
module covering all three branches (explicit `MODEBID_PUBLIC_URL` wins; a
specified non-zero bind address is used directly; an unspecified bind
address with no override falls back to real auto-detection) plus a direct
test that `detect_lan_ipv4()` itself returns a real non-loopback IPv4 (the
UDP-connect-to-`1.1.1.1:80` trick sends no packets, so this is safe in a
sandbox/CI). **Still not done, unchanged from the prior entry:** none of
this packaging has actually been deployed on potna -- confirmed live,
read-only, this session: `modebid` is still running the pre-Track-A install
from Task 5.1, bound `0.0.0.0` only because of a hand-edited
`~/.config/systemd/user/modebid.service.d/override.conf` drop-in, not
Track A's packaged `modebid.env`; `/etc/modebi` and
`/etc/dconf/db/local.d/01-modebi` don't exist on this machine yet. A real
`apt-get install`/`pair`/`remove` cycle on potna is still the next step for
Track A, and wasn't attempted this session (a bigger, system-mutating
action than an audit called for).

**Track C** (device-adaptive sizing): also correctly implemented throughout
-- `display.rs`'s trait-based backend, `/v1/display/mode` routes and
capability field, the DISP-channel iOS bridge code, and critically, the
plan's own correctness requirement that phone-mode sizing reads live
`UIScreen.nativeBounds`/`nativeScale` at connect/rotation time rather than
any hardcoded constant (confirmed by grep plus `test_track_c_bridge.py`'s
own permanent guardrail assertion that no `1170`/`2532` literal exists in
`RDPSessionViewController.mm`). The Swift-side `resize` forwarding,
`/v1/display/mode` client, and Settings toggle gated on
`capabilities.displayMode` are all real, not stubs. **One small gap, now
closed:** `shared/api/modebi-openapi.yaml`'s `POST /v1/display/mode` didn't
document the `409` response that `lib.rs`'s `DisplayError::ActiveClient`
mapping actually returns -- added. **Still not done, unchanged from the
prior entry:** no on-device phone-mode sizing/rotation test has happened,
and there's still no "Dynamic resize" entry in
`docs/host-compatibility-matrix.md` naming a real device. Also out of scope
for an audit pass.

### Debug overlay removed

`ModebiFreeRDPDiagnosticSessionViewController.m` (byte-identical in both
`apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/` and `apps/ios/Modebi/RDP/
Bridge/`) unconditionally showed two on-screen debug labels on every real
RDP session, with no `#if DEBUG`/flag gate anywhere: a scaling/resolution
label (the "Fixed WxH -- scaled to fit, not resized" / "Phone display WxH"
text referenced in several earlier portrait/display entries above) and a
scrolling connection-diagnostics log label. Neither was referenced anywhere
outside this one file, so removal was self-contained: deleted both
`UILabel` ivars, their creation in `viewDidLoad`, frame updates in
`viewDidLayoutSubviews`, `modebiUpdateScalingLabel` and its 3 call sites,
the UI-update half of `modebiRecord:`, and their `release` calls in
`dealloc`. Kept `ModebiAppendDebugLine`'s file logging to
`Documents/ModebiRDPDebug.log` intact (a separate, still-possibly-useful
mechanism -- only the on-screen label was asked to go) and left the
functional Keyboard/End buttons and the `didFailToConnect` error banner
completely untouched, since those are real production UI, not debug
instrumentation. Edited identically in both trees to keep
`test_track_c_bridge.py`'s byte-identical mirror check passing (reran after:
still 2/2).

**Verified:** `cargo test -p modebid` 35/35 (31 pre-existing + 4 new `main.rs`
tests); `python3 scripts/validate_structure.py` `VALIDATION_OK`; `test_track_c_
bridge.py` 2/2; `scripts/linux-cross/assemble-modebi-app.sh` rebuilds
`ModebiRDPBridge`/`ModebiLinuxApp` clean with the overlay code removed
(real compile against the real FreeRDP build, not just a syntax check);
`xtool install` succeeded on the same connected iPhone
(`00008110-000974400A23A01E`). **Visually confirmed by Bud on-device:** the
debug overlay is gone. This agent still has no way to drive the phone's
touchscreen or capture its screen directly (`idevicescreenshot` needs a
mounted Developer disk image this sandbox doesn't have), so this check, like
every other on-device UI check in this project's history, relied on Bud
looking at the phone himself.

**Next work:** Track A's real
`apt-get install`/`pair`/`remove` cycle on
potna, and Track C's on-device phone-mode sizing/rotation pass -- both
carried over unchanged, still the next concrete device-verification steps
once someone picks either up. Saved-profile add/switch/delete live
walkthrough (from the entry above) also still outstanding.

## 2026-10-17 (yet later) — modebi-phone resolution locked to the iPhone 14's safe area; Desktop tab rebuilt on saved profiles; keyboard/End toolbar made draggable

Three related changes, same session, done ahead of attempting Track C's
on-device pass (which was deferred to pick these up first):

1. **modebi-phone resolution, in two steps.** The `modebi-phone` account's
   connect-time fixed portrait request lived in two Swift constants
   (`RDPConnectionProfile.portraitWidth`/`portraitHeight`,
   `apps/ios/ModebiCore/Sources/ModebiCore/RDP/RDPModels.swift`) -- an
   arbitrary `720×1280` placeholder, confirmed (via the companion
   explore pass this session) to be the only thing driving that account's
   "Fixed WxH" overlay; GRD's independent (non-mirrored) session for this
   account honors whatever the client requests and never renegotiates it,
   so this is both the "change" and the "lock." First changed to
   `1170×2532` -- the iPhone 14's exact native pixel resolution (19.5:9) --
   and **Bud confirmed this on-device** by connecting with the old manual
   connect form's portrait toggle. Immediately refined to `1170×2298`:
   subtracting the rounded display's safe area (44pt top status-bar inset +
   34pt bottom home-indicator inset, both at 3x scale = 234px) so the
   remote desktop's edges land inside the safe area instead of under the
   notch/home-indicator overlay. **This final value has not yet been seen
   on-device** -- only the intermediate `1170×2532` was.
2. **Desktop tab rebuilt on the saved-profile system instead of an ad-hoc
   form.** `DesktopView.swift`'s original `connectionCard` was a standalone
   "RDP runtime spike" host/port/username/password/security form with its
   own `requestPortrait` toggle, predating the saved-profile feature
   (`HostProfileStore`/`SavedDesktopsView`, see the 2026-10-17 earlier
   entry) and never wired to it. Replaced the disconnected-state UI with
   the same `SavedDesktopsView` + "Add Desktop" (`HostSetupView`) sheet
   Home already uses, with an identical `selectAndConnect` helper (ends any
   current session, selects the profile, reconnects with its saved
   credentials). **This removes the old manual one-off connect form
   entirely** -- connecting to `modebi-phone` (or any host) now requires
   saving it as a profile first. `HostSetupView` still has no explicit
   width/height fields, so saved profiles keep getting `portraitWidth`/
   `portraitHeight`'s default unless that changes later. The connected-state
   UI (desktop surface + toolbars) is otherwise unchanged.
3. **Keyboard/End toolbar made draggable.** The combined `KeyboardToolbar`
   (shortcuts/arrow cluster) + `DesktopToolbar` (input-mode picker, keyboard
   toggle, Disconnect/Terminate) control cluster was pinned to the bottom of
   the screen; it's now a single floating group positioned via a `DragGesture`
   (`controlClusterPosition`/`controlClusterDragOffset` in `DesktopView`),
   defaulting to bottom-center, clamped so it can't be dragged fully
   off-screen. Lets the user move it off whatever part of the remote desktop
   it's currently covering.

`scripts/validate_structure.py`'s `DesktopView.swift` needle list updated
to match the rewritten file (dropped `@FocusState`/`placement: .keyboard`,
which no longer exist there; added `SavedDesktopsView`/`HostSetupView`/
`controlClusterPosition`/`DragGesture`). `PortraitProfileTests.swift`'s
three literal expectations updated to the final `1170`/`2298` values.

**Verified:** Docker `swift:6.0-noble` `swift test` in `ModebiCore`: 91/91
(unchanged count, only assertions updated). `python3
scripts/validate_structure.py`: `VALIDATION_OK warnings=0`. Real iOS SDK
compile of `ModebiCore`+`ModebiUI`+`ModebiLinuxApp` via
`scripts/linux-cross/assemble-modebi-app.sh`: `Build complete!`, twice
(once after the resolution-only change, once after the Desktop-tab/toolbar
rewrite). `xtool install` succeeded both times on the connected physical
iPhone (`CJ's iPhone (2)`, `00008110-000974400A23A01E`).

**Bud then tested on-device: items 1 (resolution) and 2 (Desktop tab) were
confirmed good; item 3 (draggable toolbar) was not** -- it stayed fixed near
the top of the screen regardless of dragging. Root cause: the first attempt
used a `GeometryReader` + absolute `.position()` for the whole cluster, with
a `DragGesture` attached to the entire `VStack` (which also contains every
`KeyboardToolbar`/`DesktopToolbar` button) -- unreliable in practice and
also likely to have the drag gesture lose to the buttons' own tap handling.
Rewrote it: dropped `GeometryReader`/`.position()` entirely in favor of the
original `ZStack(alignment: .bottom)` layout (so the default position is
provably identical to the old pinned-bottom bar, not a computed guess) with
a relative `.offset()`, and moved the `DragGesture` onto a small dedicated
grab handle (a `Capsule`) rendered above the two toolbars, so dragging and
tapping buttons no longer compete for the same touches.
`scripts/validate_structure.py`'s needle list updated again
(`controlClusterPosition` → `controlClusterOffset`/`dragHandle`). Rebuilt
(`Build complete!`) and reinstalled (`Successfully installed!`) on the same
iPhone. **Not yet re-confirmed on-device** -- this fix hasn't been seen by
Bud yet.

Track C's on-device phone-mode sizing/rotation pass (the actual reason this
session picked up the iPhone) is still not attempted -- next up once the
draggable-toolbar fix is confirmed.

## 2026-10-17 (yet later still) — Draggable bar confirmed working; keyboard-avoidance + a 3rd "Trackpad" button added

Bud confirmed the previous fix: dragging the grab handle now actually moves
the bar. Two follow-up requests, same session:

1. **Keep the bar above the system keyboard.** `modebiClampedControlBarCenter:`'s
   lower bound now also accounts for `_modebiKeyboardHeight`, kept current by
   new `UIKeyboardWillShowNotification`/`UIKeyboardWillChangeFrameNotification`/
   `UIKeyboardWillHideNotification` observers (`viewDidLayoutSubviews` doesn't
   reliably fire when the keyboard appears, so this can't just piggyback on
   the existing layout hook). Animated to match the keyboard's own
   duration/curve. Since the stored `_modebiControlBarCenter` itself is never
   overwritten by the clamp, the bar also falls back down to wherever the
   user last dragged it once the keyboard hides -- not a separate
   push-up/pull-down state machine, just the existing clamp gaining one more
   bound.
2. **A 3rd "Trackpad" button that opens/closes a floating cursor-control
   panel** (confirmed with Bud via AskUserQuestion which of two
   interpretations was meant, given a screenshot of a circled old SwiftUI
   control cluster -- picked the floating-panel reading over "change the
   whole screen's touch mode"). The bar is now 3 buttons wide
   (Keyboard/Trackpad/End). The panel itself
   (`_modebiTrackpadPanel`, `modebiInstallTrackpadPanel`) is a fixed-position
   160x160 translucent surface, hidden until toggled; panning it calls
   `moveCursorByViewportDelta:` and tapping it calls `sendMouseButtonEvent:`
   -- **not new plumbing**, these are the exact same primitives
   `RDPSessionViewController`'s own one-finger pan over the remote desktop
   already uses for its (pre-existing, undocumented-until-now) relative
   trackpad-style cursor control (`handleMousePan:`'s comment: "One-finger
   movement behaves like a trackpad"). Declared via a new category extension
   at the top of the file (same precedent as the existing
   `toggleKeyboard:`/`disconnectSession:` declarations) since they're private
   to `RDPSessionViewController.mm`'s own translation unit otherwise. The
   panel isn't itself draggable -- unlike the control bar, its whole surface
   is already a pan gesture with a different meaning, so repositioning it
   would need its own dedicated handle; not requested, so left out.
   **Real latent bug found and fixed while wiring this up:**
   `Utils.h`'s touch/mouse functions (`GetLeftMouseButtonClickEvent` etc.)
   weren't declared `extern "C"`, so Objective-C++ (`.mm`) callers compiling
   `Utils.mm` link against a C++-mangled symbol while a plain Objective-C
   (`.m`) caller -- my new code, the first one ever added to this
   file -- expects the unmangled C symbol: "undefined symbol" at link time
   even though the function is genuinely present (`lld` even hinted at the
   exact fix: "did you mean to declare ... as extern "C"?"). Fixed by
   wrapping just the touch/mouse section of `Utils.h` in an
   `#ifdef __cplusplus extern "C" { ... }` guard -- scoped narrowly since
   that's the only section any plain-.m caller touches today, not a
   whole-header change. `Utils.mm` needed no edit itself since it includes
   `Utils.h` before defining these functions, so it inherits the corrected
   linkage automatically. `Utils.h`/`Utils.mm` aren't part of
   `test_track_c_bridge.py`'s native-mirror file list and don't exist in
   this repo's native tree at all (supplied externally there, like several
   other FreeRDP vendor files) -- confirmed via `grep` before editing, so
   only the Linux-cross copy needed the fix.

`scripts/tests/test_track_c_bridge.py` 2/2 and `python3
scripts/validate_structure.py` `VALIDATION_OK` both still pass (neither
needed changes -- this entry only touched bridge `.m`/`.h` files, which
`validate_structure.py` doesn't needle-check). Real iOS SDK build via
`scripts/linux-cross/assemble-modebi-app.sh`: failed once with the
`Utils.h` linker error above, succeeded (`Build complete!`) after the fix.
`xtool install` succeeded on the same connected iPhone.

**Not yet verified on-device:** keyboard-avoidance and the Trackpad
panel/button are untested by Bud as of this entry. Track C's on-device
phone-mode sizing/rotation pass is still the next real item once these are
confirmed.

## 2026-10-17 (yet later still, again) — Trackpad replaced with a real utility key pad; default bar position moved to bottom-center

Bud clarified mid-session that the "controller" he wanted was not the
trackpad built above -- he meant a key pad (arrows, Ctrl/Tab/Shift/etc.),
closer to the dormant SwiftUI `KeyboardToolbar`'s own esc/tab/enter/arrow
cluster, just native and actually wired up this time. Two follow-on
requests landed in the same pass:

- **Trackpad panel and its pan/tap gesture handlers removed entirely**
  (`modebiTrackpadPanned:`/`modebiTrackpadTapped:`, the
  `moveCursorByViewportDelta:`/`sendMouseButtonEvent:` category
  declarations, the now-unused `#import "Utils.h"`). Replaced with
  `_modebiUtilityPad`/`modebiInstallUtilityPad`: Esc/Tab/Enter (one-shot,
  reusing the file's own pre-existing `modebiSendShortcut:` dispatch),
  Ctrl/Alt/Shift (real held-down toggles via `RDPKeyboard`'s
  `toggleCtrlKey`/`toggleAltKey`/`toggleShiftKey`, tinted blue while active
  -- looked up by view tag rather than kept as dedicated ivars), a
  Ctrl+Alt+Del button, and a 4-direction arrow cluster (also via
  `modebiSendShortcut:`). The bar's third button is now "Keys" instead of
  "Trackpad." This closes a gap Track A's own 2026-10-15 entry explicitly
  flagged and left out ("standalone Ctrl/Alt/Super modifier buttons are
  deliberately not included ... adding them needs new RDPKeyboardShortcut
  cases and matching ObjC bridge entries together") -- done here directly in
  the bridge rather than through the Swift-facing shortcut enum, since nothing
  asked for Settings/SwiftUI exposure.
- **"Remove the fixed gray bar":** the utility pad's own enclosing
  `UIView` had a `blackColor` 55%-alpha rounded-rect fill behind its
  buttons (visible even before this rename, as the Trackpad panel's
  lighter-but-still-visible fill). Removed -- the container is now
  `clearColor`, matching `_modebiControlBar`'s own convention of showing
  only the individual buttons' own backgrounds, no enclosing panel shape.
- **Default bar position moved to bottom-center, right at the safe area**
  (previously top-right). `modebiDefaultControlBarCenter` is no longer its
  own independent frame computation -- it now just calls
  `modebiClampedControlBarCenter:` with an unreachably-large y candidate,
  so "default" is really "as low as the existing clamp allows," which
  already accounts for the safe area *and* the system keyboard height. This
  means the keyboard-avoidance behavior added earlier this session now
  applies to the default (never-yet-dragged) position too, not just a
  manually-dragged one -- no separate logic needed, same clamp function
  both ways.

`Utils.h`'s `extern "C"` fix from earlier in this session was left in place
even though nothing currently calls those functions from this file anymore
-- it's a real, generally-useful fix for any future plain-.m caller, not
specific to the trackpad code that got removed.

**Verified:** `python3 -m pytest scripts/tests/test_track_c_bridge.py -v`
2/2 (byte-identical mirror confirmed after every edit); `python3
scripts/validate_structure.py` `VALIDATION_OK`. Real iOS SDK build via
`scripts/linux-cross/assemble-modebi-app.sh`: `Build complete!`. `xtool
install` succeeded on the connected iPhone (`CJ's iPhone (2)`,
`00008110-000974400A23A01E`).

**Not yet verified on-device:** none of this pass's changes (utility pad
content/buttons, gray-bar removal, bottom-center default position) have
been seen by Bud yet. Track C's on-device phone-mode sizing/rotation pass
is still the next real item once these are confirmed good.

## 2026-10-17 (yet later still, again, again) — Found the real "gray bar" (FreeRDP's own keyboard accessory toolbar); Keys pad now follows the control bar instead of overlapping it; Keyboard/Keys made mutually exclusive

Bud reported the gray bar was still there after the previous fix, that the
Keys pad was overlapping the main bar's buttons, and asked for Keyboard/Keys
to close each other. Root-caused all three:

- **The actual gray bar was never anything this session built.**
  `RDPSessionViewController`'s own base-class `keyboardToolbar` method
  (`RDPSessionViewController.mm:1146`) builds a standard `UIBarStyleBlack`
  `UIToolbar` with Esc/Ctrl/Win/Alt/Ext buttons and sets it as
  `_dummy_textfield.inputAccessoryView` -- vendor FreeRDP behavior that's
  always been there, completely separate from the SwiftUI toolbar, the
  trackpad, or the utility pad. It appears directly above the system
  keyboard any time "Keyboard" is tapped, and now visibly duplicates the
  new "Keys" pad's own Ctrl/Alt modifier buttons. Removed with one line in
  `viewDidLoad`: `[_dummy_textfield setInputAccessoryView:nil]`.
- **Keys pad overlap:** `modebiPositionUtilityPad` used to independently
  compute its own "near the bottom" position, same as the control bar's new
  bottom-center default -- the two naturally collided. Changed to anchor
  directly above wherever `_modebiControlBar.frame` currently is
  (horizontally centered on it, clamped to the safe area so it can't go
  off-screen if the bar's been dragged near an edge), and
  `modebiControlBarPanned:` now repositions the pad live during a drag if
  it's visible, so it keeps following rather than only updating on the next
  layout pass.
- **Mutual exclusivity:** extracted the show/hide logic into
  `modebiSetUtilityPadVisible:`. `modebiToggleKeyboard:` now closes the Keys
  pad first if it's open; `modebiToggleUtilityPad:` now calls the base
  class's `toggleKeyboard:` to dismiss the system keyboard first if
  `isKeyboardActive` (declared via the same private-category pattern as
  `moveCursorByViewportDelta:` was earlier, then added to the
  `ModebiControls` category here since it's not in the public header).

**Verified:** `python3 -m pytest scripts/tests/test_track_c_bridge.py -v`
2/2; `python3 scripts/validate_structure.py` `VALIDATION_OK`; real iOS SDK
build via `scripts/linux-cross/assemble-modebi-app.sh`: `Build complete!`
clean, no warnings from the new code. `xtool install` run against the same
connected iPhone.

**Not yet verified on-device:** none of these three fixes confirmed by Bud
yet. Track C's on-device phone-mode sizing/rotation pass is still the next
real item once the control-bar/Keys-pad work is finally settled.

## 2026-10-17 (yet later still, x5) — Found the actual "grey bar": SwiftUI's placeholder backdrop peeking through the deliberate safe-area margin above the remote desktop

Bud confirmed the native-bridge fixes above were right, but "the grey bar"
was still visible -- a translucent horizontal band at the *top* of the
screen, not the bottom control bar at all. Screenshots with arrows pointing
at it (`/home/bud/Downloads/11.jpeg`, `/home/bud/Downloads/1.jpeg`) made it
unambiguous this time.

Root cause, once correctly located: `DesktopView.swift`'s
`DesktopSurfacePlaceholder` (the SwiftUI backdrop behind the native RDP
session view, per its own comment "the next launch mounts iFreeRDP's
session view over this screen") fills with `Rectangle().fill(.black.gradient)`.
This session's earlier resolution change (modebi-phone fixed at
`1170×2298`, deliberately 234px shorter than the device's full `2532`
height to avoid the status bar/home indicator, see the first entry in this
chain) means the native RDP content legitimately does **not** extend to the
very top of the screen anymore -- there's a real, by-design gap there now.
`.black.gradient` (SwiftUI's automatic subtle-shading gradient modifier) is
lighter at the edge than solid black, so that gap reads as a visible
grayish translucent strip instead of blending in as plain letterboxing.
Fixed with a one-line change: `.fill(.black.gradient)` -> `.fill(.black)`.

This is the first fix in this entire chain that touches `ModebiUI` (SwiftUI)
rather than the native Objective-C bridge -- the control bar, Keys pad, and
keyboard-toolbar-removal work were all native; this backdrop is the one
piece of the connected-session screen still rendered by SwiftUI underneath
the native view.

**Verified:** `python3 scripts/validate_structure.py` `VALIDATION_OK` (no
needle references the old gradient styling). Real iOS SDK build via
`scripts/linux-cross/assemble-modebi-app.sh`: `Build complete!`. `xtool
install` succeeded on the connected iPhone.

**Not yet verified on-device:** this is the fourth round of "fix the gray
bar" this session -- waiting on Bud to confirm this is actually the one. If
confirmed, Track C's on-device phone-mode sizing/rotation pass (the
original reason this session picked up the iPhone, several rounds ago) is
next.

## 2026-10-17 (yet later still, x6) — Rebuild/install picked up a `UINavigationController` nav-bar-hide fix already in the working tree

Bud: the `.black` fix above still didn't clear the translucent bar; asked
to move on (scale instead -- see below), then asked for one more
build/install. `git status` at that point showed `ModebiFreeRDPLauncher.m`
(both trees) already modified with a real, targeted fix not covered by any
entry above: `[navigationController setNavigationBarHidden:YES animated:NO]`
added right after `RDPSessionViewController` is wrapped in a
`UINavigationController` and before it's presented, with the comment
"Hide before presentation, rather than waiting for the child
viewWillAppear: the translucent navigation bar otherwise flashes/overlays
the RDP viewport." A stock `UIKit` nav bar is exactly the kind of
translucent horizontal strip Bud's arrow screenshots pointed at -- plausibly
the real fix, independent of the SwiftUI `DesktopSurfacePlaceholder` change
two entries up (which may turn out to have been addressing a real but
different/lesser issue).

**Separate, modebi-phone-specific scale request:** Bud set the modebi-phone
account's GNOME display scale to 200% manually via Settings > Displays on
his current live session (`loginctl` confirmed session 1115, uid 1002,
active). Explained that GNOME persists per-monitor scale to
`~/.config/monitors.xml` automatically on "Apply -> Keep Changes," so 200%
should already be the default for future modebi-phone logins -- this
agent has no read access to `/home/modebi-phone/.config/` (permission
denied, no passwordless sudo available) to verify directly, and no safe way
to accept Bud's password over this channel to escalate. The one real risk:
if GRD assigns the headless/RDP virtual monitor a fresh synthetic connector
identity per session, the saved scale might not carry over to a genuinely
fresh login (as opposed to reconnecting the same still-active session).
Left as: Bud to confirm after a real logout/login, not just a reconnect.

**Verified:** mirror check (`ModebiFreeRDPLauncher.m` and
`ModebiFreeRDPDiagnosticSessionViewController.m`, both native/Linux-cross
pairs) byte-identical; `test_track_c_bridge.py` 2/2;
`validate_structure.py` `VALIDATION_OK`. Real iOS SDK build:
`Build complete!`. `xtool install` succeeded on the connected iPhone.

**Not yet verified on-device:** whether the nav-bar-hide fix actually clears
the translucent bar Bud's been pointing at across four rounds now. Track
C's on-device phone-mode sizing/rotation pass is still the pending item
once this is finally settled.

## 2026-10-18 — Swipe-to-delete on saved desktops; mouse cursor kept in view while zoomed in; grey-bar question re-asked, answered from stale context

Bud asked for three things: swipe-to-delete for saved desktop profiles,
auto-scrolling the RDP viewport so the mouse cursor never goes off-screen
once zoomed in, and whether the "mysterious grey bar" was some leftover
debug overlay. This session did **not** read this file before answering
the grey-bar question or writing its plan -- worth flagging plainly: the
answer given (that it was probably the new draggable control-bar's grab
handle) was a fresh guess made blind to the four rounds of grey-bar
investigation already recorded immediately above this entry (keyboard
accessory toolbar, SwiftUI `.black.gradient` backdrop, `UINavigationController`
nav bar -- all three already fixed and confirmed still present in the
working tree as of this entry). That guess is very likely wrong and should
be disregarded in favor of the existing thread above; the real open
question is still exactly what the previous entry left it at: whether the
nav-bar-hide fix actually cleared the bar Bud's been pointing at. No new
grey-bar code change was made this session.

**Swipe-to-delete** (`ModebiUI/Features/Home/SavedDesktopsView.swift`,
shared by both `HomeView` and `DesktopView`): replaced the long-press
`contextMenu` delete affordance with a real leading-drag swipe gesture.
Stock SwiftUI `.swipeActions` needs a `List` row, and `SavedDesktopsView`
lives inside each screen's own outer `ScrollView` -- an unbounded `List`
there has no natural height and fights that scroll view -- so the gesture
is hand-rolled instead: a new private `SwipeToDeleteRow` wraps each row in
a `ZStack`, reveals a red Delete button behind it via `DragGesture`
(clamped to `[-72, 0]`, snaps open past half width), and calls the same
existing `onDelete` closure both call sites already wire to
`ModebiAppState.deleteProfile` -- no changes needed there.

**Mouse-stays-in-view while zoomed** (`RDPSessionViewController.mm`,
mirrored byte-identical in both `ModebiLinuxApp/Sources/ModebiRDPBridge`
and `Modebi/RDP/Bridge` per this file's own established convention): added
`modebiScrollCursorIntoViewIfNeeded`, called from `moveCursorByViewportDelta:`
(1-finger relative mouse move), `moveCursorToSessionViewPosition:`
(tap-to-move), and `session:didMoveRemoteCursor:` (server-driven warps) --
the three places that already set `_cursor_view_position`. No-ops below
`minimumZoomScale` (whole desktop already fits) or while the scrollview is
already mid-pan/decelerating (so it never fights a manual 3-finger pan);
otherwise nudges `contentOffset` by the minimum amount needed to keep the
cursor inside a 24pt-margin visible rect, unanimated, matching this file's
existing "local prediction" style.

**Verified:** `python3 scripts/validate_structure.py` initially failed --
its needle list for `SavedDesktopsView.swift` still expected the removed
`contextMenu` string; updated to `SwipeToDeleteRow` instead, now
`VALIDATION_OK warnings=0`. `python3 -m pytest scripts/tests/test_track_c_bridge.py -v`
2/2, including the mirror check confirming both `RDPSessionViewController.mm`
copies are still byte-identical.

**Not verified:** this Linux box has no iOS SDK or simulator, and `ModebiUI`
itself doesn't build here (`swift build` fails on `import UIKit`,
pre-existing and unrelated to this change) -- `SavedDesktopsView.swift` was
only confirmed with `swiftc -parse` (syntax only, no type-checking), and the
`.mm` change wasn't compiled at all. The real `assemble-modebi-app.sh`/
`xtool install` pass every entry above closes with was **not** run this
time. Both features need an on-device check before trusting them; the
swipe gesture's feel (snap threshold, drag resistance) especially needs a
real finger on real glass.

## 2026-11-08 — GNOMAD Desktop (Tauri client) Phases A-D, per docs/GNOMADesktop.md

Bud asked for GNOMAD usable from a desktop (potna = Ubuntu, plus a Windows
laptop, no Mac in the setup), so the iOS SwiftUI/UIKit app can't be reused.
Wrote `docs/GNOMADesktop.md` as the design doc, then built all four of its
phases in one session: `apps/desktop/` is a new, standalone Cargo workspace
(own `[workspace]` in `src-tauri/Cargo.toml`, not a member of
`host/Cargo.toml`, same exclusion pattern `host/gnomad-desktop-spike/`
already uses) holding a Tauri 2 app plus a Vite+TypeScript UI.

**Phase A** (scaffold + API + profiles/pairing + apps/files): `api.rs` ports
`GnomadBridgeClient` (`apps/ios/GnomadCore/.../Bridge/`) method-for-method
over `reqwest`; `store.rs` replicates the iOS 4-way split -- plain-JSON
`HostProfileStore` plus three independent OS-keychain namespaces
(`CompanionTokenStore`, `KeychainCredentialStore`, `CompanionCertificatePinStore`,
all via the `keyring` crate) -- and `coordinator.rs` ports
`CompanionCoordinator.pair()`'s behavior (flips a profile to Windows/NLA
and stores the rotated RDP password + cert fingerprint when
`PairResponse.desktopServer` is present). UI: Machines/Apps/Files screens
with the Field Notes palette baked into CSS variables from
`GnomadTheme.swift`'s hand-set core tokens and derivation formulas.

**Phase B** (terminal): `terminal.rs` connects to the server-provided
`streamPath` (never hardcoded) with a bearer-token header on the WS
upgrade, always-binary frames both ways, split into independent
sender/receiver halves so a background reader task streaming to the UI
doesn't contend with foreground sends. UI shows a one-time-per-open
"this controls your host's shell" warning before creating a session, then
pipes bytes through `xterm.js`.

**Phase C** (embedded RDP + host landscape tweak): the host-side
`valid_desktop_session_dimensions` (`host/gnomadd/src/lib.rs`) dropped its
`width < height` portrait-only constraint so a desktop/laptop client can
request a landscape stream -- updated the error message,
`shared/api/gnomad-openapi.yaml`'s width/height descriptions, and
`host/gnomadd/tests/pairing.rs`'s rejection table (moved the landscape case
from "should 400" to a new "should succeed" assertion); nothing below the
HTTP layer needed a change, it was already orientation-agnostic. The RDP
client (`rdp/session.rs`, `rdp/input.rs`) drives a real
`ironrdp-connector` handshake -- TCP connect, TLS upgrade with SHA-256
fingerprint pinning (`ironrdp-tls`'s `upgrade_with_certificate_validation_callback`,
falling back to trust-on-first-use when no pin is stored yet, matching the
iOS bridge), CredSSP/NLA, connection finalization -- then an
`ActiveStage`-driven loop decoding into an RGBA `DecodedImage` and
extracting exact dirty-rect pixel slices for the UI. Input and network
share one task (`tokio::select!` over `framed.read_pdu()` and an input
`mpsc` channel) since `active_stage`/`image` are mutated by both and
aren't safe to touch from two tasks concurrently. Key-code-to-scancode
mapping lives in `ui/src/scancodes.ts`, not Rust, so `rdp/input.rs` stays
protocol-only. `coordinator.rs`'s `prepare_not_desk` ports
`CompanionCoordinator.prepareNotDesk`: Windows hosts go through
`prepare_desktop_session` with the same dimension validation as the iOS
bridge; Linux/GNOME Remote Desktop hosts just nudge display mode (rotate
preferred, then phone/mirror) and connect natively; any failure anywhere
falls back to native RDP at the requested size, never blocking. Had to pin
`ironrdp-connector` to the 0.10 line (not latest 0.12/0.13) -- the newer
line pins an exact `picky` version incompatible with the one
`host/gnomadd`'s own (unpatched, in this crate's separate workspace)
`ironrdp-server 0.13` already resolves to; discovered this by actually
trying to resolve both in one `Cargo.lock`, not by guessing from version
numbers.

**Phase D** (CI + docs): `.github/workflows/desktop.yml` adds Linux and
Windows jobs (matching the existing `host-linux.yml`/`host-windows.yml`
split rather than a matrix build), each installing the UI deps, building
the UI, then `cargo build` (full Tauri app, default features) and
`cargo test --no-default-features` (core-logic tests, no windowing deps).
Added `check_desktop_scaffold()` to `scripts/validate_structure.py`
mirroring `check_host_companion_scaffold()`'s pattern. Root `README.md`
got a "Desktop client (personal build)" section under "Get started."

A real build/link constraint shaped the whole session: `tauri` pulls in
webkit2gtk/gtk3 on Linux via `wry`, which need `-dev` system packages this
sandbox doesn't have and can't install (no passwordless sudo). Rather than
leave the whole crate uncompilable here, `tauri` sits behind a default-on
`app` Cargo feature; `cargo test --no-default-features` fully type-checks
and runs every test (`api.rs`, `store.rs`, `coordinator.rs`, `terminal.rs`,
`rdp/*.rs`, all with integration tests against a real in-process `gnomadd`
minting genuine bearer tokens, not fakes) without ever touching Tauri. The
`main.rs` command wiring itself (`AppHandle`/`State`/`Emitter` usage) stays
compiler-unverified until `desktop.yml`'s CI run or a build on Bud's own
machine.

**Verified:** `cargo test --workspace` in `host/` stays green after the
landscape tweak (including the new landscape-acceptance assertion);
`cargo test --no-default-features` in `apps/desktop/src-tauri` passes all
20 tests; `npm run build` type-checks and bundles the UI; `python3
scripts/validate_structure.py` -> `VALIDATION_OK warnings=0`.

**Not verified:** the Tauri command wiring in `main.rs` (blocked on
`glib-sys`'s build script, no sudo here for `libwebkit2gtk-4.1-dev` etc.)
-- first real compiler check is `desktop.yml`'s CI run. A live RDP
connect-and-render loop against potna (GNOME Remote Desktop, port 3390) or
the Windows laptop, cert-pinning UX, dirty-rect rendering performance,
input latency, and the landscape `/v1/desktop/session` flow end-to-end on
Windows all need Bud's actual machines, which this container can't reach.
