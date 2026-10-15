# Modebi Phases 0–2 Closeout Implementation Plan

> **For Hermes:** Use subagent-driven-development skill to implement this plan task-by-task. This is a plan only; no implementation, commit, or push has been performed.

> **2026-10-14 build-system update:** This plan was written assuming t640
> (Xcode/XcodeGen, the "Working rule" and Task 0.2 below) is the only way to
> build/run the iOS app. During this plan's own execution, t640 turned out
> to be badly unstable that session (repeated freezes and network drops —
> a pre-existing hardware/driver issue, not caused by this work; see
> `HANDOFF.md`). In response, a second, proven build path was built and
> documented at `apps/ios/ModebiLinuxApp/` (a SwiftPM package built
> directly via `xtool` on Linux) — see `scripts/linux-cross/README.md` for
> the recipe. It was used to verify a **complete real RDP session**
> end-to-end (connect, render, pointer click/select, keyboard, clean
> disconnect) on the physical iPhone, and separately to run Tasks 2.1/2.2's
> actual unit tests natively on Linux (`apps/ios/ModebiCore`, a SwiftPM
> package `ModebiLinuxApp` depends on — see that commit history for why
> the file paths below don't match where this code actually landed). t640
> is still needed for exactly one narrow step this path can't do itself —
> `ibtool --compile` for `.xib` → `.nib` — but that's near-instant on any
> Mac, not a sustained build, so it doesn't carry the freeze risk below.
> Treat the official t640/XcodeGen path as still authoritative for
> anything that needs Modebi's actual App Store signing team (`xtool`
> signs with whatever Apple ID it has configured instead), but don't block
> on t640 being reachable for everything else anymore.

**Goal:** Close the original MVP plan’s Phases 0–2 with a reproducible, secure-enough LAN/VPN-only iPhone RDP experience and a truthful native shell, without implementing the companion or later phases.

**Architecture:** Preserve `RDPClient` as the SwiftUI/FreeRDP boundary, but make the current modal iFreeRDP controller report actual connection, failure, and dismissal events back into app state. Keep one non-secret `HostProfile` in local persistence, credentials and certificate trust in Keychain, and companion-dependent UI explicitly unavailable until Phase 3/4. Do not equate presenting a controller with an established RDP connection.

**Tech Stack:** SwiftUI/Swift Testing (iOS 17+), existing Objective-C iFreeRDP bridge and external pinned FreeRDP build on t640, Keychain/Security, XcodeGen, Python structural checks, physical iPhone 14 and Ubuntu GNOME Remote Desktop. Paths below are relative to `/home/bud/modebi`. **As of 2026-10-14,** the FreeRDP build and the full app build/sign/install/launch cycle can also run entirely on Linux via `xtool` + a custom CMake cross-toolchain (`scripts/linux-cross/`) — see the update note above.

---

## Baseline and scope

Source: `.hermes/plans/2026-10-12_003519-modebi-mvp-implementation-plan.md`, especially Tasks 0.1–2.4. At planning time local `main` is clean at `e5fef2b`. Existing: README/architecture/security/test docs, matrix, XcodeGen manifest, RDP protocol/fake/coordinator tests, desktop spike UI, Home/Settings skeleton, external iFreeRDP integration, and documented real iPhone GNOME Remote Desktop render, pointer click, keyboard, and End-button proof (`HANDOFF.md:106-139`). Existing Python structure check passes. **Not proven:** rotation/resize, reconnection, host persistence, Keychain, native toolbar input, or release-quality certificate handling. `scripts/validate_freerdp_spike.py` still says `render_control=not_proven`, contradicting the later device evidence. Current `FreeRDPAdapter.connect` sets `.connected` after modal presentation; `disconnect`, `resize`, and shortcut methods do not command the live RDP session. `ModebiAppState` uses `.allowUnverifiedForLocalSpikeOnly`; change that before calling Phase 1 complete. The external t640 FreeRDP checkout has local patches that are not reproduced by a clean Modebi checkout.

**Excluded:** pairing, bridge client, host apps, app launching, files/terminal implementation, Ubuntu `.deb`, and full Phase 6 dogfood. Home may display locked explanatory cards, not working-looking no-op buttons. No cloud/public-RDP path. Do not interpret a stored credential or trusted certificate as permission to send raw RDP onto a public address.

**Working rule:** For each code task, add a failing Swift test (or explicit manual integration check when the behavior cannot be unit-tested), run it red, implement the minimum, rerun green, then commit that task’s exact files. Originally: `xcodebuild` and device tests run on t640; Python checks on Linux are structural only; the t640 must be booted into macOS, signing runs from its GUI-unlocked Terminal.app, with the USB-connected unlocked phone; follow `docs/ios-device-build.md` instead of blindly reusing stale IPs/identifiers. **As of 2026-10-14:** pure-Swift logic (no FreeRDP bridge) can run its red/green loop natively on Linux via `swift test` in `apps/ios/ModebiCore` — no t640, no cross-compilation — and full device install/launch (including bridge code) can run via `xtool install`/tapping the icon through `apps/ios/ModebiLinuxApp`, with t640 needed only for the one-time `ibtool` XIB compile step. Never record RDP passwords or pairing tokens in test logs.

## Phase 0 — finish the decisions and evidence (original Tasks 0.1–0.3)

### Task 0.1: Reconcile RDP proof with documentation

**Files:** Modify `docs/rdp-spike.md`, `docs/host-compatibility-matrix.md`, `docs/test-plan.md`, `README.md`, `scripts/validate_freerdp_spike.py`; optionally create `docs/rdp-device-evidence.md` if the spike doc is unwieldy.

**Steps:** (1) Add a dated result separating simulator/unsigned build, signed device installation, NLA+GFX connect/redraw, pointer click, typing, End, and still-untested rotation/reconnect. (2) Record the *actual* potna OS version, display-server mode, GRD session type and test iPhone from host/device evidence before marking any compatibility row tested; **do not** assume potna is Ubuntu 24.04 or that its GRD session is mirrored. If the original matrix rows don't match, add a truthful row and leave the planned rows untested. (3) Make the Python checker parse the new proof record or require explicit evidence markers for `render_control=pass`; no hard-coded optimistic pass and no stale `not_proven` result. (4) Update README/test-plan decision log: FreeRDP feasibility passed on the recorded configuration, product-level UX/security gates remain. (5) Run `python3 scripts/validate_structure.py && python3 scripts/validate_freerdp_spike.py`; expected: both succeed and the spike checker no longer contradicts the documented proof. Commit only these files with `docs(rdp): reconcile device proof and compatibility evidence`.

### Task 0.2: Make the RDP integration reproducible

**Files:** Modify `docs/rdp-spike.md`, `docs/ios-device-build.md`, `scripts/t640/stage-freerdp-ios-spike-runbook.py`, `apps/ios/project.yml`; create a checked-in patchset or scripted patch under `scripts/t640/freerdp-patches/` **only for upstream changes actually required**.

**Steps:** (1) Inventory the t640 external checkout's exact FreeRDP SHA, local diff, libraries/frameworks, and file-level licenses; redact credentials and machine-specific artifacts. (2) Separate essential patches (e.g. `ExternalProject` include, input tap path) from diagnostic-only changes. (3) Stage deterministic patch application with SHA/preimage checks and an actionable failure if checkout has unexpected changes; don't vendor binaries or claim clean reproducibility until this is exercised. (4) Document version, legal notices for copied MPL-2.0 iOS files, build commands, Xcode toolchain, project.yml's absolute-path assumptions, and the console-signing step. (5) On t640, run clean checkout → patch → framework build → XcodeGen → unsigned app build using the runbook; attach exit codes/log locations to docs. `git diff --check` on Linux. Commit with `build(ios): reproduce pinned FreeRDP integration`. If clean reproduction fails, leave Phase 0 open and record the precise blocker rather than checking it off.

**2026-10-14 update:** t640 reproduction of this step repeatedly froze the
machine (a pre-existing hardware/driver issue — see `HANDOFF.md`'s freeze
entries — not something this task's steps caused). The *same* clean
checkout → patch → framework build sequence is now proven reproducible on
Linux instead, with no t640 involved: `scripts/linux-cross/README.md`
documents clone → patch (`scripts/t640/freerdp-patches/0001-ios-integration.patch`
plus a not-yet-merged `scripts/linux-cross/freerdp-linux-overrides.patch`
overlay) → CMake/Ninja build → the same frameworks t640 would have
produced. This doesn't close Phase 0 as originally scoped (t640/Xcode
reproduction is still blocked), but it does mean "is the pinned FreeRDP
integration reproducible at all" has a real, demonstrated answer: yes, on
Linux. Treat the t640-specific reproduction as a separate, still-open
sub-goal rather than a hard blocker on everything downstream.

## Phase 1 — make the RDP proof a usable desktop (original Tasks 1.1–1.4)

### Task 1.1: Replace optimistic connection state with real session callbacks

**Files:** Modify `apps/ios/Modebi/RDP/RDPClient.swift`, `FreeRDPAdapter.swift`, `ModebiFreeRDPSessionLauncher.swift`, `Bridge/ModebiFreeRDPLauncher.h`, `Bridge/ModebiFreeRDPLauncher.m`, `Bridge/ModebiFreeRDPDiagnosticSessionViewController.h`, `Bridge/ModebiFreeRDPDiagnosticSessionViewController.m`, `apps/ios/Modebi/Services/ConnectionCoordinator.swift`; tests in `apps/ios/ModebiTests/RDPClientContractTests.swift` and `ConnectionCoordinatorTests.swift`.

**Steps:** (1) Write a fake-launch test: presenting the controller leaves state `.connecting`; only a simulated `sessionDidConnect` yields `.connected`; failure yields `.failed`; remote disconnect clears state and permits retry. Red run on t640. (2) Define one `@MainActor` typed session-event sink (`connected`, `failed(message:)`, `disconnected`) across Objective-C/Swift and ensure callbacks are marshalled to main; store a weak controller/session handle to prevent a retain cycle. (3) Wire upstream `sessionDidConnect`, `didFailToConnect`, `sessionDidDisconnect`, and explicit End to the coordinator. Preserve the existing `needsRedraw` diagnostic, but it is evidence, not the sole connected-state signal. (4) Dismiss the modal and reset state on all terminal paths; don't relaunch a duplicate controller after an unrelated scene-phase change. (5) Run focused Swift tests and an on-device connect → End → Home → reconnect check. Commit `fix(rdp): reflect actual session lifecycle`.

### Task 1.2: Establish certificate policy and network guard before saving secrets

**Files:** Modify `apps/ios/Modebi/App/ModebiApp.swift`, `apps/ios/Modebi/RDP/FreeRDPBookmarkDraft.swift`, `FreeRDPAdapter.swift`, `Bridge/ModebiFreeRDPLauncher.m`, upstream bridge files as necessary, `docs/security.md`; test `apps/ios/ModebiTests/RDPClientContractTests.swift`.

**Steps:** (1) Test that normal builds default to certificate verification/prompt and do not silently accept an untrusted cert; test public-address refusal is not bypassed by choosing a permissive certificate option. (2) Remove `.allowUnverifiedForLocalSpikeOnly` from normal runtime. **Do not merely change the Swift enum:** inspect where iFreeRDP actually handles trust and plumb policy through to that code; if it ignores the policy, fail closed and document a blocker. (3) Support user-visible certificate fingerprint/prompt and remembered host-specific trust only if the upstream API allows reliable comparison. On changed cert, require renewed explicit confirmation; reject silently changed certs. (4) Avoid logging passwords or persisting them in FreeRDP bookmark files; update `docs/security.md` with what RDP/NLA and local Keychain do and don't secure. (5) On device test unknown cert, accepted cert, changed cert, and public address rejection. Commit `fix(rdp): enforce certificate and network policy`. If certificate prompt is impossible in the current integration, this task is a **stop gate**—do not declare phases closed with permanent unverified mode.

### Task 1.3: Connect toolbar actions to the real session

**Files:** Modify `apps/ios/Modebi/RDP/RDPClient.swift`, `FreeRDPAdapter.swift`, `ModebiFreeRDPSessionLauncher.swift`, `Bridge/ModebiFreeRDPLauncher.{h,m}`, `Bridge/ModebiFreeRDPDiagnosticSessionViewController.{h,m}`, `apps/ios/Modebi/Features/Desktop/DesktopView.swift`, `DesktopToolbar.swift`; test `apps/ios/ModebiTests/RDPClientContractTests.swift`.

**Steps:** (1) Write tests that keyboard and disconnect requests reach an injected active-session driver, and that disconnected requests don't queue for a future unrelated connection. (2) Expose explicit bridge calls for keyboard toggle and disconnect via the active session handle, rather than the current no-op `showKeyboard`, queued shortcuts and state-only adapter disconnect. (3) Ensure closing via embedded End and via Modebi toolbar follow the same lifecycle path. (4) Replace the placeholder's active-state label with truthful current status; maintain a visible Home escape. (5) On phone verify keyboard open/type/close, toolbar disconnect, modal dismissal, reconnection, and reachable controls in both orientations. Commit `feat(rdp): wire session toolbar to live controls`.

### Task 1.4: Wire scene lifecycle and reconnect safely

**Files:** Modify `apps/ios/Modebi/App/ModebiApp.swift`, `apps/ios/Modebi/Services/ConnectionCoordinator.swift`, `apps/ios/Modebi/RDP/FreeRDPAdapter.swift`; test `apps/ios/ModebiTests/ConnectionCoordinatorTests.swift`.

**Steps:** (1) Add tests for background→foreground, transient failure with bounded retries, explicit End preventing auto-reconnect, repeated `.active`, and no simultaneous session presentations. (2) Send SwiftUI `scenePhase` to coordinator via `.onChange`; keep one in-flight connect task and cancel/ignore stale generations. (3) On background, follow observed iFreeRDP behavior—either suspend or genuinely disconnect; never show `.connected` after a dead session. On foreground retry with backoff and a user-visible Retry action; no infinite rapid loop. (4) Never retain raw password indefinitely as the sole reconnect path: retrieve from Keychain when Phase 2 persistence is available, and clear in-memory copies when user disconnects. (5) Device test 30-second background and one transient network interruption; capture logs/results. Commit `fix(rdp): coordinate background and reconnect`.

### Task 1.5: Portrait/landscape and resize gate

**Files:** Modify `apps/ios/Modebi/Features/Desktop/DesktopView.swift`, `apps/ios/Modebi/RDP/FreeRDPAdapter.swift`, `Bridge/ModebiFreeRDPDiagnosticSessionViewController.m`; tests `apps/ios/ModebiTests/RDPClientContractTests.swift`, `docs/host-compatibility-matrix.md`.

**Steps:** (1) Test that size changes are forwarded while connected and ignored/deferred appropriately otherwise. (2) Measure viewport/safe area after rotation and either negotiate a real supported desktop resize through FreeRDP or letterbox/scale with honest UI; remove false assumptions from `requestedSize` (currently only records a tuple). (3) On iPhone rotate portrait→landscape→portrait repeatedly while clicking/typing; check bitmap content, tap mapping, overlay safe areas, and controls. (4) Record whether GRD supports dynamic resize in the matching compatibility row; if not, state the fallback behavior explicitly. Commit `feat(rdp): handle orientation and resize honestly`.

## Phase 2 — native one-host shell (original Tasks 2.1–2.4)

### Task 2.1: Persist only one non-secret host profile

**Files:** Modify `apps/ios/Modebi/Models/HostProfile.swift`; create `apps/ios/Modebi/Services/HostProfileStore.swift`, `apps/ios/ModebiTests/HostProfileStoreTests.swift`.

**Steps:** (1) Test empty, save, relaunch/load, replace-one-host, corrupt-data, and invalid-port cases. (2) Add only essential connection metadata: host, RDP port, username, display name, chosen security mode; keep bridge port optional for later and never serialize passwords/tokens. Use a versioned Codable payload and a `UserDefaults`-backed injection seam for tests. (3) Validate trimmed hostname and port 1…65535 on save; surface failures instead of silently substituting 3389 on invalid input. (4) Run `xcodebuild test -project Modebi.xcodeproj -scheme Modebi -destination 'platform=iOS,id=<XCODE_DEVICE_ID>'` on t640 (first run `xcodegen generate`); expected all existing and new tests green. Commit `feat(ios): save one non-secret host profile`.

### Task 2.2: Keep the RDP credential in Keychain

**Files:** Create `apps/ios/Modebi/Services/KeychainCredentialStore.swift`, `apps/ios/ModebiTests/KeychainCredentialStoreTests.swift`; modify `apps/ios/Modebi/App/ModebiApp.swift` and `ConnectionCoordinator.swift`.

**Steps:** (1) Write tests using an injected Keychain access layer/fake for save, read, replace, delete, missing and inaccessible credential errors. (2) Use `kSecClassGenericPassword`, service `systems.paperweight.modebi.rdp`, and account keyed to the single profile ID; require device-only access when unlocked, with explicit behavior if unavailable after background. Do not put RDP passwords in `HostProfile`, `UserDefaults`, shell args or logs. (3) Save credential only after a validated profile; on profile replacement delete the old credential if identity changes. (4) Reconnect reads through the credential seam and surfaces a missing-password prompt rather than pretending it can reconnect. (5) On-device relaunch and password-change checks; inspect persisted profile to confirm it contains no secret. Commit `feat(ios): store RDP password in Keychain`.

### Task 2.3: Onboard one host with truthful connection testing

**Files:** Create `apps/ios/Modebi/Features/Onboarding/OnboardingView.swift`, `apps/ios/Modebi/Features/Hosts/HostSetupView.swift`, `apps/ios/Modebi/Features/Hosts/ConnectionTestView.swift`; modify `apps/ios/Modebi/App/RootView.swift`, `ModebiApp.swift`, `apps/ios/Modebi/Features/Settings/SettingsView.swift`; add `apps/ios/ModebiTests/HostSetupTests.swift`.

**Steps:** (1) Test validation (empty host, invalid/overflow port, missing username/password as applicable), save-on-success, failed connection retaining editable inputs, and editing the existing single host. (2) Show “Connect to your Ubuntu computer,” LAN/VPN-only warning, and GRD-specific credentials/NLA help without hard-coding potna's address. (3) Make Test Connection perform a real RDP handshake/session state transition rather than a mere TCP reachability probe; if test opens the full-screen RDP controller, label it `Connect & test` and save only after explicit confirmation. (4) Route launch/reconnect through the saved profile and Keychain, not the current transient `@State` fields in `DesktopView`. (5) Verify fresh install→save→connect→kill app→relaunch→reconnect and edit/replace host on device. Commit `feat(ios): onboard one saved Ubuntu host`.

### Task 2.4: Home grid and Settings without deceptive actions

**Files:** Modify `apps/ios/Modebi/Features/Home/HomeView.swift`, `SettingsView.swift`, `apps/ios/Modebi/App/RootView.swift`; create `apps/ios/Modebi/Features/Home/AppGridView.swift`, `HomeDockView.swift`, `ModebiAppIcon.swift` only where useful; test `apps/ios/ModebiTests/HomeNavigationTests.swift`.

**Steps:** (1) Test Desktop and Settings navigation without companion, and companion-only cards being disabled or opening an explicit “Pair Modebi Host to unlock” explanation—not empty callbacks. (2) Build a restrained native Home with host status, Desktop primary action, Settings and labeled locked Terminal/Files/host-app placeholders; do not populate fake installed apps. (3) Ensure Full Desktop is always one obvious tap away from Home; add search only when app data exists in Phase 4. (4) Respect Reduce Motion, 44pt targets, and immediate feedback; simulator snapshot/manual device check in portrait/landscape. Commit `feat(ios): make Home useful without companion`.

### Task 2.5: Direct touch, trackpad, and keyboard shortcut controls

**Files:** Create `apps/ios/Modebi/Features/Desktop/KeyboardToolbar.swift`, `VirtualTrackpadView.swift`, `apps/ios/Modebi/RDP/RDPKeyboardShortcut.swift` if splitting the existing enum makes sense; modify `DesktopToolbar.swift`, `InputMode.swift`, `FreeRDPAdapter.swift`, `Bridge/ModebiFreeRDPDiagnosticSessionViewController.m`; extend `apps/ios/ModebiTests/RDPClientContractTests.swift`.

**Steps:** (1) Test Esc, Tab, Ctrl/Alt/Super combinations, arrows, right click, keyboard toggle and direct/trackpad selection against an injected driver that records events. (2) Map the buttons to actual FreeRDP input APIs via the active session; the existing `pendingShortcuts` array is not a transport. Do not offer a mode toggle whose behavior stays unchanged. (3) Keep touch gestures out of the native UI overlay so RDP content continues receiving taps; preserve the tested upstream indirect-pointer click patch. (4) Verify each control *actually affects the Ubuntu desktop* on physical iPhone, 44pt+ targets, portrait/landscape and hardware pointer compatibility. If trackpad semantics cannot be completed safely, gate Phase 2 rather than relabel direct touch as trackpad. Commit `feat(rdp): complete phone input controls`.

### Task 2.6: Closeout verification and decision record

**Files:** Modify `docs/test-plan.md`, `docs/host-compatibility-matrix.md`, `docs/rdp-spike.md`, `README.md`, `HANDOFF.md` (append a concise new entry; do not erase historical evidence); update `scripts/validate_structure.py` to require the new seams without claiming runtime proof.

**Steps:** (1) Run Linux `python3 scripts/validate_structure.py && python3 scripts/validate_freerdp_spike.py`. (2) On t640 run XcodeGen, Swift tests on the real device or a working simulator, and a clean unsigned build; signed device build/install via console Terminal.app. Record exact commands, exit codes, date, device/OS and log paths. (3) Manually test a fresh install, one-host save, password Keychain persistence, certificate prompt/change, connection/render/click/type, direct/trackpad and shortcuts, rotate twice, 30-second background/foreground, network interruption, End and reconnect, Home fallback, and visible locked companion features. (4) Update the compatibility matrix *only for the configuration actually used*, with unsupported cells explicit. (5) Mark 0/1/2 closed only when every gate below passes; otherwise record unresolved blocker and next action. Commit `docs: record phases 0–2 acceptance evidence`.

## Acceptance gates

- **Phase 0:** docs match actual physical device evidence; host configuration is identified correctly; external FreeRDP build is reproducible or reproducibility remains an explicit blocker. Linux checks pass. *(2026-10-14: reproducibility is demonstrated on Linux via `scripts/linux-cross/`; the t640/Xcode-specific reproduction remains a separate, still-open blocker — see the Task 0.2 update above.)*
- **Phase 1:** a physical iPhone securely connects over LAN/VPN to the recorded Ubuntu/GRD setup, renders, clicks, types, responds to true disconnect, rotates with usable display/input, and survives background/network reconnect or clearly reports inability. Connected state is driven by FreeRDP events. Production path does not use silently unverified certificate policy.
- **Phase 2:** one host survives app relaunch; password resides only in Keychain; onboarding rejects invalid targets; native Home has functioning Desktop and Settings, truthful locked companion cards; touch/trackpad/shortcut toolbar actually drives remote input. Real-device test results and matrix row are documented.
- **No false green:** Python structure checks and simulator tests cannot substitute for signed physical-iPhone interaction. Device unavailable, certificate failure, absent patched FreeRDP checkout, or unsupported resize must be recorded as blockers rather than assumed success.

## Risks / decisions to make during execution

1. **External FreeRDP dependency:** current absolute t640 path and uncommitted upstream patches could make a clean build impossible; pin/patch deterministically before broadening UI. *(2026-10-14: mitigated by the Linux build path, which reproduces the same pinned FreeRDP build deterministically without t640's absolute-path/local-patch fragility — see `scripts/linux-cross/README.md`. The t640-specific reproduction risk itself is unchanged.)*
2. **Certificate security:** current spike bypass must be removed or this cannot be called a secure MVP foundation. Confirm the actual upstream verification callback before choosing trust UI.
3. **RDP lifecycle:** UIKit modal callbacks may not align with Swift async `connect`; model session states explicitly, avoid fake success after presentation and duplicate sessions.
4. **GNOME Remote Desktop behavior:** dynamic resolution and background recovery may be unsupported for the tested configuration; pick a truthful fallback and document it rather than fabricating transport support.
5. **Scope:** do not make Phase 2 depend on implementing `modebid`. Companion feature unlocks remain for Phases 3–4.

## Suggested implementation order

0.1 → 0.2 → 1.1 → 1.2 → 1.3 → 2.1 → 2.2 → 2.3 → 1.4 → 1.5 → 2.4 → 2.5 → 2.6. Keep each numbered task's steps as short red/green/verify/commit slices; break bridge changes into smaller commits when implementation reveals separable substeps. Pause at the certificate or reproducibility gate rather than polishing the Home screen around an insecure or non-repeatable core.
