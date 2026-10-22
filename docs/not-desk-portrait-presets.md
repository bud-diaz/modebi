# Not-Desk Portrait Presets Implementation Plan

> **For Hermes:** Use subagent-driven-development skill to implement this plan task-by-task. This document is a plan only; no code, build, install, or display configuration has been changed.

**Goal:** Have Not-Desk request a portrait virtual RDP display and let each paired host choose among a small set of portrait aspect-ratio presets, without changing ordinary Desktop RDP or the physical Ubuntu screen.

**Architecture:** Persist a typed portrait preset separately from the existing ordinary Desktop `preferredWidth`/`preferredHeight` on `HostProfile`. On Not-Desk connection only, resolve it to a bounded even `(width,height)` pair, pass that through the existing RDP profile/bookmark to the native session, and use that *same pair* for initial connection and any DISP monitor-layout request. Do not rotate/scale a GNOME monitor via `gdctl` or change the `.deb` initially. Verify final *negotiated* virtual framebuffer on a real device; a request is not proof the host accepted it.

**Tech Stack:** Swift (`ModebiCore`, `ModebiUI`), Objective-C++ FreeRDP bridge (`ModebiLinuxApp` and mirrored Xcode-target bridge), GNOME Remote Desktop on Ubuntu, `swift test`, iOS SDK cross-build, physical iPhone.

---

## Current evidence and boundaries

- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/RDPSessionViewController.mm:822-834` hard-codes Not-Desk `CGSizeMake(3840,2160)` for both initial sizing and `modebiRequestPhoneDisplaySize:`; `apps/ios/Modebi/RDP/Bridge/RDPSessionViewController.mm` mirrors it.
- `ModebiAppState.swift:87-95` zeroes preferred dimensions in phone mode; `ModebiFreeRDPLauncher.m:154-159` also zeroes FreeRDP desktop dimensions so the native controller chooses its hard-coded size. Both overrides must change together; editing one return value alone is insufficient for reliable end-to-end preset delivery.
- `ios_freerdp.mm:148-167` accepts only 200…4096 per side, rounds dimensions down to even values, and sets RDP orientation from width versus height. `RDPSession.mm:300-323` uses `sizeForFitScreenForSession:` only when either dimension is zero. Confirm exactly when the initial DISP request is sent during implementation; preserve the existing RDP capability/connection sequencing.
- `HostProfile.swift` has optional fields and old saved profiles must still decode. `SetupScreen.swift:117-141` contains the Not-Desk toggle; it is per active paired host. Ordinary Desktop profile dimensions already exist and must remain independent.
- The host `.deb` has an optional fixed **landscape** `3840×2160 @ 375%` geometry feature (`host/modebid/src/geometry.rs`, `modebid.env`); it ships off. Keep it off for portrait tests. If an installation explicitly enabled it, disable that feature only with an independently approved recovery plan; do not silently change installed host config.
- The previous live compositor `ApplyMonitorsConfig` attempt crashed GNOME Shell. No direct `gdctl set` (including `--verify`), virtual-primary promotion, physical-monitor mutation, daemon/package install, or account/session restart is part of this plan. A new iOS binary is the primary deliverable; a `.deb` rebuild is not presumed necessary.

## Proposed product behavior

- Default for new or old Not-Desk profiles with no preset: **Balanced · 9:19.5 · 720×1560** (initial candidate, not a claim the host supports it). Alternatives: **Classic · 9:16 · 720×1280** and **Tall · 9:20 · 720×1600**. All are portrait, even, and within the bridge's bounds. Label them as *requested display size*, not guaranteed display size. Avoid a free-form resolution editor in this first release.
- Keep a chosen preset per saved host (not globally, not keyed to phone hardware); persist it even if Not-Desk is temporarily toggled off. Switching the preset in Setup affects the **next** session only, not an active RDP session. Explain that rotating the handset scales the fixed portrait desktop to fit; it does not rotate the Ubuntu virtual screen. Reconsider the default only after reading on-device font size and negotiated resolution.
- Failure policy: if GRD keeps a landscape framebuffer or rejects a preset, show/record the *actual negotiated size* and retain access to ordinary Desktop mode. Do not pretend a successful network handshake proves portrait, silently force GNOME transform, or affect the HDMI monitor.

### Task 1: Pure preset model and migration (TDD)

**Files:** Create `apps/ios/ModebiCore/Sources/ModebiCore/Models/NotDeskPortraitPreset.swift`; modify `apps/ios/ModebiCore/Sources/ModebiCore/Models/HostProfile.swift`; create `apps/ios/ModebiCore/Tests/ModebiCoreTests/NotDeskPortraitPresetTests.swift`.

1. RED: write `@Test` cases proving all three enum cases map to `(720,1280)`, `(720,1560)`, `(720,1600)`, are strictly portrait/even/in 200…4096, decode a legacy `HostProfile` JSON without the new key, and preserve a saved choice through JSON round-trip. Run `cd apps/ios/ModebiCore && swift test --filter NotDeskPortraitPresetTests`; expect failures before code.
2. GREEN: add `public enum NotDeskPortraitPreset: String, CaseIterable, Codable, Sendable, Identifiable` with `classic`, `balanced`, `tall`, computed `width`, `height`, `title`, `id`, and `static let defaultPreset = .balanced`. Add `public var notDeskPortraitPreset: NotDeskPortraitPreset?` to `HostProfile`, defaulting to nil in its initializer, and use `profile.notDeskPortraitPreset ?? .defaultPreset` at read time. Do **not** replace `preferredWidth`/`preferredHeight` or make old JSON fail to decode.
3. Re-run filtered tests and full `swift test` from `apps/ios/ModebiCore`. Commit model/tests separately once green.

### Task 2: Selection UI and persistence (TDD where testable)

**Files:** Modify `apps/ios/ModebiUI/Sources/ModebiUI/App/ModebiAppState.swift` and `apps/ios/ModebiUI/Sources/ModebiUI/Features/Setup/SetupScreen.swift`; optionally add a pure selection/persistence test to `NotDeskPortraitPresetTests.swift` if logic is extracted to Core.

1. RED: test host-A/host-B independently retain presets after save/load, toggling Not-Desk off/on does not erase the choice, and legacy nil displays the default. Use the existing `HostProfileStore` test fixtures rather than touching real keychain data.
2. GREEN: `setNotDeskPortraitPreset(_:) throws` should mutate a copied active `HostProfile`, call the existing `persist(updating:asActive:)`, and update `hostProfile` only after success (same pattern as `setPhoneDisplayEnabled`). Add a `Picker("Not-Desk display shape", ...)` immediately below the toggle; only allow edits for paired, display-capable Not-Desk. Include the dimensions and a one-line next-session/rotation explanation. Surface save errors through the existing `displaySaveError`.
3. Run Core tests and iOS SDK UI typecheck using the documented command in `scripts/linux-cross/README.md:21-57`; inspect the rendered UI on device for truncation/accessibility. Do not commit generated build output. Commit when green.

### Task 3: Feed the chosen portrait dimensions into the RDP request (TDD)

**Files:** Modify `apps/ios/ModebiUI/Sources/ModebiUI/App/ModebiAppState.swift`; test `apps/ios/ModebiCore/Tests/ModebiCoreTests/RDPClientContractTests.swift` or a new narrow Core helper test (UIKit state itself is iOS-only).

1. RED: capture the next `FreeRDPBookmarkDraft` from the existing injected-launcher test harness. For phone mode, assert the selected portrait dimensions are passed unchanged; for ordinary Desktop, assert its saved dimensions/viewport fallback are unchanged. Also cover a host with no preset. Keep tests independent of an actual RDP connection.
2. GREEN: in `launchSession(_:password:phone:)`, set `target.preferredWidth/Height` from the active host's typed preset only when `phone == true`; stop assigning zero. Guard host identity/selection so a stale or different host's preset cannot leak into another profile. If needed, extract a pure resolver in Core to make these cases directly testable. Do not repurpose the ordinary Desktop preferred-size fields as stored preset state.
3. Re-run targeted and full Core tests. Commit when green.

### Task 4: Make the native bridge use one consistent request (TDD + native compile)

**Files:** Modify `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/ModebiFreeRDPLauncher.m`, `.../RDPSessionViewController.mm`, and their mirrors at `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPLauncher.m` and `.../RDPSessionViewController.mm`; update `scripts/tests/test_track_c_bridge.py` with meaningful assertions.

1. RED: add structural/contract tests for: no hard-coded `3840×2160` in the phone sizing path; no zeroing of requested dimensions in the launcher; the requested portrait dimensions remain the source of truth for initial FreeRDP settings **and** later DISP requests; paired copies match. Run `/usr/bin/python3 -m pytest scripts/tests/test_track_c_bridge.py -q` and confirm failure first.
2. GREEN: remove the launcher's phone-mode zero override. Have the session controller retain validated requested phone dimensions from the session settings at creation/initial connect rather than re-reading mutable *negotiated* framebuffer settings after the server responds; otherwise later rotations could accidentally re-send a host-chosen landscape size. Reuse the retained dimensions for `sizeForFitScreenForSession:` (if invoked) and `modebiRequestPhoneDisplaySize:`. Validate both sides are even, portrait and in 200…4096; fail closed or select the explicit default on an invalid preset, not `3840×2160`. Mirror changes byte-for-byte across the Linux/Xcode bridge tracks; update outdated comments in `ios_freerdp.mm` about half-resolution sizing without changing scale factors from 100.
3. GREEN: verify rotation never swaps width/height or changes chosen aspect ratio, and DISP unavailable/failure remains a graceful no-op. Run focused Python tests, full `/usr/bin/python3 -m pytest scripts/tests -q`, `python3 scripts/validate_structure.py`, and `git diff --check`. Build the full app with `scripts/linux-cross/assemble-modebi-app.sh` per its README; a Swift-only build does **not** prove Objective-C++ bridge compilation. Commit when green.

### Task 5: Live read-only acceptance and release gate

**Files:** Update `docs/host-compatibility-matrix.md` and an appropriate short Not-Desk help/settings description only after observed results.

1. Capture a read-only baseline with `/usr/bin/python3 scripts/ubuntu/probe-display-topology.py` while disconnected. Verify that the host geometry environment is off and ordinary Desktop/mirror connectivity still works; do not change GNOME display settings.
2. Install the newly built/signed **iOS app** on a connected test iPhone using the proven `xtool` route in `scripts/linux-cross/README.md` after the build succeeds. Keep the existing `.deb` in place. For each preset: select it, start a new Not-Desk session (no other RDP client connected), wait for settled bitmap, photograph/read the actual negotiated `Fixed W×H` overlay, and run the read-only topology probe while connected. Confirm `Meta-0` is distinct from `HDMI-2`, requested/actual sizes, phone screenshot fit/dock/touch mapping, and HDMI-2 unchanged. End the session and verify restore, then repeat. Test rotation, reconnect, per-host saved choice, and Desktop-mode regression.
3. If GRD overrides a portrait request, stop and record requested-versus-actual evidence. Consider a separately scoped host-side investigation with explicit physical recovery and user approval; **do not** ship misleading preset claims or enable `MODEBID_PHONE_GEOMETRY=apply`. If all three work, document observed sizes and any performance/readability tradeoffs. Do not distribute/package-publish without a separate release decision.

## Acceptance criteria

- Selection is available only for capable Not-Desk hosts, persists per host across restart, and never changes ordinary Desktop profile sizing.
- Each preset requests a portrait resolution on first connection and the same resolution on later DISP requests; iPhone rotation does not turn the remote desktop landscape.
- On-device test records the *final* negotiated portrait framebuffer and separate `Meta-0`; HDMI-2 remains at its baseline geometry. Graceful failure when DISP is unavailable; no GNOME display mutation by the app or plan.
- Tests and full iOS app build pass; legacy HostProfile JSON decodes; mirrored native bridge copies agree.

## Open questions / tradeoffs

- The proposed 720px widths trade sharpness for readable GNOME UI and lower stream cost. Compare at least Classic vs Tall on an actual phone before finalizing Balanced as default; perhaps the live GRD virtual output advertises only a mode that forces an adjustment.
- Exact UIKit/Core testability: `ModebiAppState` imports UIKit, so pure preset/persistence/size-resolution logic belongs in Core; verify the existing test fixture can capture the real launch path. Static needle checks alone are not behavioral proof.
- GNOME may negotiate a different final resolution after the initial RDP request (historically observed in mirror mode). The real extended-session measurement determines whether a host-side follow-up is necessary, not assumptions about the `.deb`.
