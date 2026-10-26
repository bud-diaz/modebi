# Windows Primary-Mirror Audit Remediation Plan

> **For Hermes:** Use the `subagent-driven-development` skill to implement this plan task-by-task.

**Goal:** Close the Windows Not-Desk primary-mirror correctness, official-iOS availability, truthful UX, documentation, validation, and acceptance gaps found in the 2026-10-25 audit before making a support or release claim.

**Architecture:** Keep Windows primary mirror as a one-session, memory-only logical RDP stream layered over unchanged DXGI capture of the physical primary display. Make the reservation survive an unauthenticated connection but not credential rotation, use exactly one stream-to-source transform for mouse and touch, and expose only host-confirmed state in the iPhone UI. The normal Xcode app must use the same supported connection path as the Linux-cross variant, or Windows Not-Desk must remain unavailable and unmarketed.

**Tech Stack:** Rust (`gnomadd`, IronRDP, Windows DXGI/`SendInput`/`InjectTouchInput`), Swift/SwiftUI, Objective-C FreeRDP bridge, XCTest/SwiftPM, Cargo, GitHub Actions, Python validation scripts, real Windows 10/11 + iPhone acceptance testing.

---

## Scope and non-negotiable boundaries

- Do not create, extend, rotate, promote, resize, or otherwise mutate a Windows display.
- Do not add a Windows driver, service/SYSTEM helper, alternate RDP port, firewall opening, or persistent monitor configuration to solve these defects.
- Do not consume a primary-mirror reservation until RDP authentication succeeds.
- Do not allow a reservation created for superseded pairing credentials to be restored or reused.
- Bars are non-interactive for new mouse/touch contacts. Cleanup releases may clamp only to end an already-live contact.
- Do not state that Windows Not-Desk is tested/supported until Task 9 has recorded real Windows+iPhone evidence.
- Keep the pre-existing dirty worktree files out of these commits unless their owner explicitly asks to include them: `host/packaging/debian/postinst`, `host/.cargo/`, and `scripts/tests/test_debian_postinst.py`.

## Audit findings this plan closes

1. Pre-auth `size()` moves a request from `pending` to `locked`; a failed authentication then clears `locked`, losing the request.
2. RDPEI touch clamps stream coordinates to native output dimensions before applying `MirrorGeometry`, which can shift scaled touches and turn bar contacts into injections.
3. `apps/ios/Gnomad/App/GnomadApp.swift` hard-disables native phone-display support, so the official Xcode application cannot enter the Windows Not-Desk flow.
4. Windows fallback is safe but silent; active-session source-to-stream disclosure is transient instead of persistent.
5. Platform dispatch favors persisted `HostProfile.hostPlatform` instead of the paired host’s decoded capability platform.
6. API/docs/CI validation are incomplete or stale; structural validation is failing; no physical acceptance evidence supports a release claim.

---

### Task 1: Preserve a prepared request through failed authentication

**Objective:** A raw RDP connection that reaches pre-auth `size()` but never authenticates must leave an unexpired reservation available to the next valid connection, while credential rotation still permanently invalidates it.

**Files:**
- Modify: `host/gnomadd/src/desktop_server/session_request.rs:111-232`
- Modify: `host/gnomadd/src/desktop_server/mod.rs:208-324`
- Modify: `host/gnomadd/tests/windows_primary_mirror.rs`

**Step 1: Write the failing lifecycle test**

Add a test representing the actual callback order, not the existing simplified helper:

```rust
store.prepare(config()).unwrap();
assert_eq!(store.reserve_connection(), ReservationResult::Reserved);
assert_eq!(store.lock_pending_request_for_active_connection(), Some(config()));
store.disconnect(); // authentication failed before updates()
assert_eq!(store.reserve_connection(), ReservationResult::Reserved);
assert_eq!(store.lock_pending_request_for_active_connection(), Some(config()));
assert_eq!(store.consume_on_authenticated_session_start(), ConsumeResult::Consumed(config()));
```

Add companion tests for: expiration while locked; listener `clear()` dropping both pending/locked state; and credential rotation after `size()` preventing restoration after a failed handshake.

**Step 2: Run the targeted test and verify it fails**

Run:

```bash
cd host
cargo test -p gnomadd --test windows_primary_mirror failed_preauth -- --exact
```

Expected: FAIL with the subsequent lock/consume yielding no request.

**Step 3: Introduce explicit provisional-lock state**

Replace the bare locked config with state that retains the original monotonic expiry and whether restoration is permitted. `lock_pending_request_for_active_connection()` may still select the size before authentication, but must retain enough information to return an unexpired request to `pending` on unauthenticated disconnect.

`clear_for_credential_rotation()` must invalidate both pending state and restoration permission for any in-flight lock. It must not retract a size already handed to IronRDP, but when that connection disconnects the old request must disappear.

`consume_on_authenticated_session_start()` must take the provisional lock exactly once. `disconnect()` restores only an unexpired, restoration-permitted lock that was never consumed.

**Step 4: Run tests and formatting**

Run:

```bash
cd host
cargo fmt --check --all
cargo test -p gnomadd --test windows_primary_mirror
cargo test -p gnomadd
```

Expected: PASS. The new test proves `on_accept → size → failed auth → on_disconnected → valid auth` retains the request; rotation/restart tests prove it cannot leak across security boundaries.

**Step 5: Commit**

```bash
git add host/gnomadd/src/desktop_server/session_request.rs \
  host/gnomadd/src/desktop_server/mod.rs \
  host/gnomadd/tests/windows_primary_mirror.rs
git commit -m "fix(windows): preserve mirror request through failed auth"
```

### Task 2: Make RDPEI and mouse use identical stream-space geometry

**Objective:** Every down/move contact is evaluated in the RDP logical stream coordinate system before mapping to the native physical-primary rectangle.

**Files:**
- Modify: `host/gnomadd/src/desktop_server/touch.rs:298-345`
- Modify: `host/gnomadd/src/desktop_server/input.rs`
- Modify: `host/gnomadd/src/desktop_server/mirror_geometry.rs` only if a shared bounds helper is needed
- Modify: `host/gnomadd/tests/windows_primary_mirror.rs`
- Modify/add: focused `touch.rs` tests in its existing test module

**Step 1: Write failing coordinate tests**

Test a deliberately divergent geometry such as native `720×1440` rendered into stream `720×1560`, where fitted content is vertically inset. Assert:

- a down/move in either bar yields no RDPEI injection;
- an in-content RDPEI point maps to exactly the same source point as mouse mapping;
- the last stream-content row does not get prematurely clamped to native `height - 1` before geometry conversion;
- `Up`/`Cancel` for an established contact produce a legal release coordinate without generating a new contact in a bar;
- native/no-geometry behavior is byte-for-byte unchanged.

**Step 2: Run the focused tests and verify failure**

Run:

```bash
cd host
cargo test -p gnomadd --test windows_primary_mirror
cargo test -p gnomadd desktop_server::touch::tests --lib
```

Expected: the divergent source/stream test exposes the pre-map clamp.

**Step 3: Map before clamping to source bounds**

Derive session bounds from `MirrorGeometry.target()` when geometry is present; otherwise use `OutputInfo.width`/`height`. Reject down/move points outside stream bounds or in bars through `map_input`. Do not clamp stream coordinates to native dimensions before calling geometry.

For `Up`/`Cancel`, use `map_input_clamped` only after clamping to stream bounds so cleanup releases the existing Windows contact. Keep physical output offsets (`output.left`, `output.top`) applied after mapping.

Extract/reuse a small pure helper shared by the mouse and touch conversion paths rather than duplicating scale and bar behavior.

**Step 4: Run host validation**

Run:

```bash
cd host
cargo fmt --check --all
cargo test -p gnomadd --test windows_primary_mirror
cargo test -p gnomadd
```

Expected: PASS, including an explicit test that bars do not start mouse or RDPEI contacts.

**Step 5: Commit**

```bash
git add host/gnomadd/src/desktop_server/touch.rs \
  host/gnomadd/src/desktop_server/input.rs \
  host/gnomadd/src/desktop_server/mirror_geometry.rs \
  host/gnomadd/tests/windows_primary_mirror.rs
git commit -m "fix(windows): unify primary-mirror touch mapping"
```

### Task 3: Enable the feature only through a verified official iOS bridge

**Objective:** Make the official Xcode application capable of the Windows primary-mirror flow without falsely enabling unsupported Linux phone-display behavior.

**Files:**
- Modify: `apps/ios/Gnomad/App/GnomadApp.swift:8-31`
- Modify as needed: `apps/ios/Gnomad/RDP/Bridge/GnomadFreeRDPLauncher.m`
- Modify as needed: `apps/ios/Gnomad/RDP/Bridge/RDPSessionViewController.mm`
- Reference: `apps/ios/GnomadLinuxApp/Sources/GnomadLinuxApp/GnomadApp.swift:8-30`
- Modify: `apps/ios/GnomadUI/Sources/GnomadUI/App/GnomadAppState.swift`
- Test: the narrow GnomadCore tests that cover RDP profile/draft dimensions; add an Xcode bridge smoke check if the target supports one.

**Step 1: Establish the actual bridge capability**

Compare the official bridge with the Linux-cross bridge’s `resizeSession` and `configurePhoneDisplay` calls. Determine whether Windows primary mirror needs only the pre-negotiated RDP width/height or also needs the patched next-session phone-display mode. Do not infer this from the Linux display-mode feature.

**Step 2: Add a failing app-state/profile test**

Test that a paired Windows host whose desktop server is supported can prepare a host-accepted stream and launch with the returned stream dimensions in the official app’s RDP draft. Test that a Linux profile stays disabled unless the official bridge supports its distinct display-mode requirement.

**Step 3: Wire the official target minimally**

Expose the same safe launch/resize/configure closures that the Linux-cross app provides, but gate each behavior by the actual bridge capability. Replace the unconditional `nativePhoneDisplaySupported: false` with a capability representation that can enable Windows primary-mirror sizing independently of unsupported Linux display-mode/DISP work.

If the official native bridge cannot safely pass the requested RDP dimensions, stop this task: retain the disabled state, document the limitation honestly, and do not make product claims.

**Step 4: Validate both app paths**

Run:

```bash
cd apps/ios/GnomadCore && swift test
BUNDLE="$HOME/.swiftpm/swift-sdks/darwin.artifactbundle"
cd ../GnomadUI
XCODE_EXTRA_PLATFORM_FOLDERS="$BUNDLE/Developer/Platforms" \
PATH="$BUNDLE/toolset/bin:$PATH" SDKROOT= \
swift build --configuration debug --build-system swiftbuild \
  --triple arm64-apple-ios --toolset "$BUNDLE/toolset-swb.json" --package-path .
```

Then build the official Xcode/XcodeGen target on macOS and install it with the documented `xtool` route before Task 9.

**Step 5: Commit**

```bash
git add apps/ios/Gnomad apps/ios/GnomadCore apps/ios/GnomadUI
git commit -m "fix(ios): enable verified Windows Not-Desk bridge"
```

### Task 4: Use host-reported platform capability and retain an honest result

**Objective:** Dispatch Windows versus Linux preparation from paired-host capability data, and preserve enough ephemeral state to explain success or fallback.

**Files:**
- Modify: `apps/ios/GnomadCore/Sources/GnomadCore/Services/CompanionCoordinator.swift:80-130`
- Modify: `apps/ios/GnomadUI/Sources/GnomadUI/App/GnomadAppState.swift:45-85,250-265,303-362`
- Modify: `apps/ios/GnomadCore/Sources/GnomadCore/Bridge/GnomadBridgeModels.swift` only if the result needs a typed failure/disclosure case
- Modify: `apps/ios/GnomadCore/Tests/GnomadCoreTests/CompanionCoordinatorTests.swift`

**Step 1: Write failing coordinator tests**

Cover all of these cases:

- capabilities report Windows while a legacy saved profile has no platform or says Linux: call `/v1/desktop/session`;
- capabilities report Linux: retain `/v1/display/mode` behavior;
- old/unsupported Windows host: native fallback with a typed reason;
- `409`, `503`, network failure, malformed response, and unauthorized response: native fallback with a truthful message; unauthorized additionally clears pairing;
- accepted response: preserve exact source and stream sizes only for the current session and use stream dimensions in the outgoing RDP profile.

**Step 2: Introduce typed preparation outcome**

Replace the ambiguous `.native` fallback alone with a typed outcome such as:

```swift
enum NotDeskPreparation {
  case native
  case nativeFallback(message: String)
  case linuxPhoneDisplay
  case windowsPrimaryMirror(sourceWidth: Int, sourceHeight: Int,
                            streamWidth: Int, streamHeight: Int)
}
```

Use `capabilities?.platform` when it is available; saved profile platform remains only a pre-refresh/bootstrap hint. Validate host-returned dimensions before putting them into the RDP draft.

**Step 3: Persist session-only disclosure state**

Keep the accepted source/stream sizes and fallback message in `GnomadAppState` until the session ends. Clear them on terminal disconnected/failed state, not merely when SwiftUI transitions to the native RDP view.

**Step 4: Run tests**

Run:

```bash
cd apps/ios/GnomadCore
swift test --filter CompanionCoordinatorTests
swift test
```

Expected: PASS with explicit tests for capability/profile disagreement, fallback reason, and dimension validation.

**Step 5: Commit**

```bash
git add apps/ios/GnomadCore apps/ios/GnomadUI
git commit -m "fix(ios): disclose Windows Not-Desk preparation result"
```

### Task 5: Show truthful setup, fallback, and active-session UI

**Objective:** Users can tell whether they have an ordinary native mirror or an accepted Windows primary stream, without implying a virtual Windows display.

**Files:**
- Modify: `apps/ios/GnomadUI/Sources/GnomadUI/Features/Setup/SetupScreen.swift:151-184,320-351`
- Modify: `apps/ios/GnomadUI/Sources/GnomadUI/Features/Connection/ConnectingScreen.swift`
- Modify: the actual active RDP/session overlay discovered in `apps/ios/GnomadUI` or `apps/ios/Gnomad/RDP/`
- Modify: `apps/ios/GnomadUI/Sources/GnomadUI/App/GnomadAppState.swift`
- Test: extract format/copy decisions into GnomadCore pure tests where possible.

**Step 1: Add pure display-state tests**

Test exact messages for:

- accepted Windows: `Primary 1920 × 1080 → phone stream 720 × 1560`;
- native fallback: `Not-Desk mirror unavailable; connecting at primary size.`;
- Linux phone display remains distinct;
- Windows setup copy never uses “virtual display,” “extended,” “resized primary,” or a claim that the monitor changed.

**Step 2: Gate controls from actual availability**

Show the Windows title/preset controls only when the paired, authoritative capability says Windows and `desktopServer == "supported"`. Keep Linux governed by its separate display capability. Disable with an explanatory state rather than showing an apparently functional Windows control on stale pairing data.

**Step 3: Add persistent active-session disclosure**

Render the accepted primary-to-stream dimensions in the active-session Node/overlay, not solely `ConnectingScreen`. On first accepted letterboxed session, give a concise, dismissible explanation that bars preserve the PC screen shape and are not an additional desktop. Render a fallback banner before/while native RDP begins when preparation failed.

**Step 4: Build and inspect accessibility**

Run the Task 3 iOS SDK compile. On a real iPhone, verify Dynamic Type, VoiceOver labels, portrait/landscape layout, and that the active disclosure stays visible after `.connected` clears `connectionFlow`.

**Step 5: Commit**

```bash
git add apps/ios/GnomadCore apps/ios/GnomadUI apps/ios/Gnomad
git commit -m "fix(ios): make Windows mirror status explicit"
```

### Task 6: Repair contract/docs/CI validation without inflating support claims

**Objective:** Make automated checks cover all changed contracts and ensure documentation says exactly what has been observed.

**Files:**
- Modify: `shared/api/gnomad-openapi.yaml:103-151`
- Modify: `.github/workflows/host-windows.yml`
- Modify/add: a workflow for Swift Core tests and OpenAPI/structure validation, or extend the existing Linux workflow’s path filters
- Modify: `scripts/validate_structure.py` and `scripts/tests/test_gnomad_no_legacy.py` only if their contract must change
- Modify: `docs/gnomad-verification-tracker.md`
- Modify: `docs/windows-host.md:23-42`
- Modify: `docs/security.md:95-113`
- Modify: `docs/host-compatibility-matrix.md` only to remove unsupported claims; add observed facts only in Task 9.

**Step 1: Add/repair failing validation coverage**

- Remove the stale OpenAPI statement that transformation/input are “implemented later.”
- Add a contract check that the OpenAPI route, Swift Codable shape, and Rust status mappings remain aligned.
- Fix the tracked legacy-name violations in `docs/gnomad-verification-tracker.md`, or update the explicit allowlist only when the term is a necessary historical reference.
- Decide the untracked packaging test separately; do not make validation depend on ignored/unrelated generated or local work.
- Expand CI paths so `apps/ios/**`, `shared/api/**`, `docs/**`, and relevant validation scripts trigger an appropriate check. At minimum, changed Swift Core files run `swift test`; OpenAPI/docs contract changes run the validator.

**Step 2: Correct release language**

Until Task 9 passes, `docs/windows-host.md` must say the primary-mirror implementation is unverified on a physical Windows+iPhone path. Preserve statements about no display mutation and secure-desktop limitations, but remove “tested fallback” language.

The compatibility matrix must retain the dated native-mirror spike as historical evidence, not evidence for `/v1/desktop/session` or phone-sized streams.

**Step 3: Run repository validation**

Run:

```bash
cd host && cargo fmt --check --all && cargo test --workspace
cd ../apps/ios/GnomadCore && swift test
cd ../../..
/usr/bin/python3 -m pytest scripts/tests -q
python3 scripts/validate_structure.py
git diff --check
```

Expected: all commands exit 0. If disk space prevents a Windows cross-link, record that as an environment blocker; do not replace a real Windows CI result with a fabricated claim.

**Step 4: Commit**

```bash
git add shared/api .github scripts docs apps/ios/GnomadCore
git commit -m "ci: validate Windows primary-mirror contracts"
```

### Task 7: Run Windows CI and package verification

**Objective:** Ensure the final commits, not an earlier local commit, have CI evidence and a package artifact suitable for controlled device testing.

**Files:**
- No source changes expected unless CI exposes a defect.

**Step 1: Push only after a clean intended diff**

Run:

```bash
git status --short
git diff --check
git log --oneline origin/$(git branch --show-current)..HEAD
git push -u origin HEAD
```

Verify unrelated local changes are neither staged nor included.

**Step 2: Monitor the final SHA**

Run:

```bash
gh run list --branch "$(git branch --show-current)" --limit 10
gh run watch <run-id> --exit-status
```

Expected: Windows host test/package workflow plus the expanded contract/iOS workflow pass for the final commit SHA.

**Step 3: Inspect package output**

Verify the produced MSI has the expected host binary, scheduled-task behavior, and firewall component without changing requested firewall scope or ports. Do not install it on the production machine before Task 9’s approved test window.

### Task 8: Perform the real Windows + iPhone acceptance gate

**Objective:** Gather the evidence needed to decide whether the full-primary letterboxed stream is useful enough to ship.

**Files:**
- Modify after observation only: `docs/host-compatibility-matrix.md`
- Optionally create: `docs/2026-10-xx-windows-primary-mirror-acceptance.md` with sanitized evidence if Bud approves retaining it.

**Step 1: Capture baseline**

On the test Windows PC, record primary monitor identity, resolution, scaling, orientation, virtual-desktop coordinates, active GNOMAD task/firewall rule, and baseline native mirror behavior. This is read-only. Do not change Windows display settings.

**Step 2: Install only validated artifacts**

Install the CI-produced MSI and the official, newly built iPhone application over LAN or Tailscale. Confirm the paired capability response identifies Windows and `desktopServer: supported`.

**Step 3: Exercise every preset and input path**

For every supported portrait preset, start a fresh session and record source/stream dimensions, first frame time, CPU, sustained usability, visual aspect fit, all content corners/center, drag/scroll/keyboard, mouse fallback, RDPEI touch, and taps in every bar. Confirm bar taps do nothing.

**Step 4: Exercise lifecycle/security cases**

Test wrong-password/pre-auth failure followed by correct authentication, expiration, listener restart, re-pair/credential rotation, background/reconnect, ordinary Desktop after Not-Desk, Windows reboot/logon task, secure desktop/UAC, and disconnect. Confirm monitor topology/mode stays unchanged before/during/after every case.

**Step 5: Record a bounded product decision**

Update the compatibility matrix with the actual Windows edition/build, monitor mode, requested/returned dimensions, tested results, limits, and whether the feature is useful enough to ship. If it is not, document it as an unshipped/experimental fallback; do not call it portrait workspace support.

---

## Final acceptance checklist

- [ ] A failed pre-auth RDP attempt preserves an unexpired request; credential rotation/restart does not.
- [ ] Mouse and RDPEI use one stream-to-source mapping, and bars cannot begin input.
- [ ] The official iOS target can perform the verified Windows flow, or feature availability remains honestly disabled.
- [ ] The app discloses native fallback and retains accepted primary-to-stream information while connected.
- [ ] Capability platform, not stale profile metadata, selects the Windows/Linux preparation path.
- [ ] OpenAPI, host docs, security docs, matrix wording, structure validation, and CI match the implementation and observation status.
- [ ] Final Windows and iOS CI runs pass for the implementation SHA.
- [ ] A real Windows+iPhone acceptance pass proves monitor invariance and records all limitations before a support/release claim.
