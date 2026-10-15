# Modebi Phase 4 Implementation Plan (iOS companion integration)

> Companion to `docs/2026-10-12_003519-modebi-mvp-implementation-plan.md`
> (Phase 4's original task definitions) and
> `docs/2026-10-15_103530-modebi-parallel-completion-plan.md` (Tracks A/B,
> now merged to `main` per `9b85d92`/`HANDOFF.md`). This doc replaces "Phase
> 4" as a one-line forward reference with a concrete plan grounded in the
> actual code Tracks A and B left behind, not the original plan's assumed
> file layout.

## What's actually true now (checked, not assumed)

- Tracks A and B are both merged to `main`. `cargo test` in `host/` is
  19/19 green per `HANDOFF.md`'s merge entry. The iOS side has **no Swift
  toolchain in this sandbox either** (`swift`/`cargo` both absent here) --
  same caveat Track A's own entry already flagged. Treat anything below
  that needs `swift build`/`swift test` as needing a session/device that
  has the toolchain (potna, or a `swiftly`-provisioned sandbox), not this
  one.
- The real iOS module layout is the SwiftPM packages
  `apps/ios/ModebiCore` (testable logic: models, `RDPClient`/
  `FakeRDPClient`/`FreeRDPAdapter`, `ConnectionCoordinator`,
  `HostProfileStore`, `KeychainCredentialStore`) and `apps/ios/ModebiUI`
  (SwiftUI views, `ModebiAppState`). **Not** the
  `apps/ios/Modebi/Services/...` paths the original Phase 4 task
  definitions used -- those predate the SwiftPM split and no longer match
  where code lives. `ModebiUI` has no test target yet (checked
  `Package.swift` -- only `ModebiCore` has `ModebiCoreTests`).
- Track A already left Phase-4 landing spots in place on purpose:
  `HostApp.swift`'s doc comment says it mirrors `apps.rs`'s `DesktopApp`
  "so Task 4.3 can decode it directly"; `ModebiAppState.isCompanionPaired`/
  `.hostApps` are explicitly stubbed at MVP defaults "until Task 4.3 feeds
  them real data"; `AppGridView`'s `onPairHost`/`onSelectHostApp` closures
  are empty no-ops waiting to be wired; `HostProfile.bridgePort` already
  exists on the model.
- Track B's companion is real and independently verified on potna per
  `docs/host-compatibility-matrix.md`'s 2026-10-15 entries: pairing over
  `/v1/pair`, authenticated app launch (`nautilus`, `ptyxis` processes
  observed), and a raw-WebSocket terminal session all worked end to end.
  Files (`files.rs`) has Rust traversal-rejection tests but no recorded
  manual potna run -- fine, the original B3 task didn't require one either.
- `/v1/session/disconnect` and `/v1/session/terminate` are still `501`
  stubs in `shared/api/modebi-openapi.yaml`; `CapabilitiesResponse` already
  has a `session_control` field hardcoded to `"unsupported"` in
  `host/modebid/src/lib.rs`.
- **Scope decision for 4.4, confirmed with Bud:** GRD on potna mirrors the
  user's actual live GNOME login (`docs/host-compatibility-matrix.md`) --
  there's no separate remote-only session to kill. "Terminate" stays
  `session_control: "unsupported"` for MVP; no logout/lock code gets
  written. See Task 4.4 below.

## Ordering

4.1 → 4.2 → 4.3 sequentially (each depends on the previous one's types),
same single agent, since all three touch the same `ModebiCore`/`ModebiUI`
files. 4.4 last and separate, since it's the one task touching both
`host/modebid` and iOS in the same step -- matches the parallel-completion
plan's existing call on this.

---

## Task 4.1 — `ModebiBridgeClient`

**New design, not in the original plan:** introduce a `CompanionCoordinator`
in `ModebiCore`, parallel to the existing `ConnectionCoordinator`. This
keeps all new testable orchestration logic inside `ModebiCore` (which
already has a test target) instead of growing `ModebiAppState` directly
(which lives in `ModebiUI`, has no test target, and is meant to stay thin
glue -- see how it already just holds and forwards `connectionCoordinator`
rather than implementing RDP logic itself).

**Files (create under `apps/ios/ModebiCore/Sources/ModebiCore/Bridge/`):**
- `ModebiBridgeModels.swift` -- `Codable` mirrors of the OpenAPI schemas:
  `PairRequest`/`PairResponse`, `CapabilitiesResponse` (reuse field names
  from `host/modebid/src/lib.rs`'s struct: `appDiscovery`, `appLaunch`,
  `files`, `terminal`, `sessionControl`), `LaunchResponse`, `ErrorResponse`.
  Reuse the existing `HostApp` model for `/v1/apps` (Track A already built
  it to match).
- `ModebiBridgeClient.swift` -- protocol, same shape as `RDPClient`:
  `func health() async throws -> Bool`, `func pair(code: String) async
  throws -> PairResponse`, `func capabilities() async throws ->
  CapabilitiesResponse`, `func listApps() async throws -> [HostApp]`,
  `func launchApp(id: String) async throws -> LaunchResponse`.
- `URLSessionModebiBridgeClient.swift` -- real implementation. Base URL
  from `HostProfile.host` + `HostProfile.bridgePort` (default `8765` per
  `modebid`'s bind default in `docs/security.md`). Attaches `Authorization:
  Bearer <token>` from the token store (below) on every call except
  `health`/`pair`, matching the OpenAPI `security: []` overrides.
- `FakeModebiBridgeClient.swift` -- scripted test double, same style as
  `FakeRDPClient` (`public var` knobs for forcing failures, `public
  private(set)` call logs).
- `ModebiBridgeError.swift` -- `.unauthorized`, `.network(Error)`,
  `.decoding(Error)`, `.server(status: Int, message: String)` so views can
  render "user-readable states" (the original plan's own rule).
- `CompanionTokenStore.swift` (in `.../Services/`, not `.../Bridge/`) --
  same shape as `KeychainCredentialStore` but a distinct Keychain service
  constant (`"systems.paperweight.modebi.companion"`), keyed by
  `HostProfile.id`. This is the token storage `HostProfileStore`'s own
  comment already anticipated ("passwords or tokens... live in Keychain").
- `CompanionCoordinator.swift` (in `.../Services/`) -- `@Observable
  @MainActor`, constructed with a `ModebiBridgeClient` + `CompanionTokenStore`.
  Exposes `isPaired: Bool`, `hostApps: [HostApp]`, `capabilities:
  CapabilitiesResponse?`, `lastError: ModebiBridgeError?`, and methods
  `pair(code:) async`, `refreshApps() async`, `launchApp(_:) async ->
  Bool` (returns whether the caller should switch to Desktop).

**Wiring:** `ModebiAppState` gains `public let companionCoordinator:
CompanionCoordinator` next to `connectionCoordinator`. Delete the stub
`isCompanionPaired`/`hostApps` properties -- `HomeView`/`AppGridView` read
`appState.companionCoordinator.isPaired`/`.hostApps` directly, the same way
`HomeDockView` already reads `appState.connectionCoordinator.state`
directly rather than through a mirrored field.

**Tests:** `apps/ios/ModebiCore/Tests/ModebiCoreTests/ModebiBridgeClientTests.swift`
using a mock `URLProtocol` (the plan's own stated technique) to verify
request shape (path, method, `Authorization` header presence/absence per
endpoint) and decoding for all five calls -- contract-level, no live host
needed. Add `CompanionCoordinatorTests.swift` for pair/refresh/launch state
transitions using `FakeModebiBridgeClient`, same style as
`ConnectionCoordinatorTests.swift`.

**Manual verification (needs a toolchain + potna, not this sandbox):** call
`/v1/health` from a device/simulator against potna's already-verified
`modebid`.

---

## Task 4.2 — Pairing UI

**Files:**
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Hosts/PairHostView.swift` --
  code-entry `Form`, same visual style as `HostSetupView`
  (`saveError`/`saveErrorTick`/`sensoryFeedback` pattern). Calls
  `appState.companionCoordinator.pair(code:)`. On success, show the
  returned capabilities (original plan's UX note) and dismiss.
- Modify `HomeView.swift`: wire `AppGridView`'s existing `onPairHost: {}`
  to present `PairHostView` as a `.sheet`.
- Modify `SettingsView.swift`: add a "Companion" section showing
  `companionCoordinator.capabilities` once paired (currently `SettingsView`
  only has static `Connection`/`Safety` sections).

**Error states:** expired code -> `410` -> distinct message; reused/invalid
code -> `400` -> distinct message. Both map from `ModebiBridgeError.server`
using the OpenAPI's documented status codes.

**Tests:** none at the `PairHostView` level -- `ModebiUI` has no test
target, and the existing precedent (`HostSetupView` itself has none either)
is to keep all testable logic in `ModebiCore` and leave `ModebiUI` views as
thin wrappers verified manually/on-device. `CompanionCoordinator.pair`'s
success/expired/reused paths are already covered by 4.1's
`CompanionCoordinatorTests`.

**Manual verification:** pair against potna's real `modebid` (already
proven reachable per the compatibility matrix); confirm reused/expired code
shows the right inline error, not a generic failure.

---

## Task 4.3 — Wire app discovery to the Home grid

**Files:**
- Modify `CompanionCoordinator` (from 4.1) -- `pair(code:)` success
  triggers `refreshApps()` automatically; also call `refreshApps()` on
  foreground while already paired (hook into the same `scenePhase` plumbing
  `RootView` already has for `ConnectionCoordinator.handleScenePhase`).
- Modify `HomeView.swift`: wire `AppGridView`'s `onSelectHostApp` closure to
  `await appState.companionCoordinator.launchApp(app.id)`; on success,
  `appState.selectedTab = .desktop`; on failure, show an inline error with
  an "Open Desktop" fallback button (original plan's explicit requirement
  that failure must not trap the user).
- Add search: a `.searchable(text:)` modifier on `HomeView`'s
  `ScrollView`/`NavigationStack` bound to a simple filtered-by-name
  computed property over `hostApps` -- small addition, no new type needed.

**Not in scope here:** `AppGridView` already has disabled `Terminal`/
`Files` icons gated on `isCompanionPaired` (Track A built them as
placeholders). Wiring those to real UI is not itemized under 4.1-4.4 in
the original plan and the files/terminal APIs don't have an iOS UI task
assigned anywhere yet -- leave them disabled; don't expand scope.

**Tests:** `CompanionCoordinatorTests` covers `refreshApps`/`launchApp`
success and failure paths against `FakeModebiBridgeClient`.

**Manual verification:** on potna, pair, confirm discovered apps
(Nautilus/Ptyxis, per the compatibility matrix's launch-verification entry)
render in the grid, tap one, confirm it switches to Desktop and the process
actually launches host-side.

---

## Task 4.4 — Session controls (single-threaded, both sides)

**Scope, confirmed with Bud:** "disconnect" and "terminate" are not
symmetric. Disconnecting the phone while preserving the host session is
already exactly what `ConnectionCoordinator.forceDisconnect()` does today
-- it's a client-side RDP disconnect, and GRD mirroring the host's own
live login means the host session was never going to end anyway. It needs
no new host endpoint. "Terminate" would mean logging out or locking the
user's own live GNOME desktop from a phone tap -- out of scope for MVP.
`session_control` stays `"unsupported"` with a clear reason string;
`/v1/session/disconnect` and `/v1/session/terminate` get replaced with
honest responses, not real logout/lock logic.

**Rust (`host/modebid/src/session.rs`, new):** mirror `launch.rs`'s
`LaunchSupport` pattern:
```rust
enum SessionControlSupport {
    Unsupported(String), // "would end the host user's own desktop session; not safe for MVP"
}
```
Replace the two `501 Planned` routes in `lib.rs` with handlers that return
`503` + this reason via the existing `ErrorResponse` shape (consistent
with how `launch_app` already returns `503` for `app_launch_unsupported`).
`CapabilitiesResponse.session_control` keeps reporting `"unsupported"` --
no change needed there, just make it come from `SessionControlSupport`
instead of a hardcoded literal, for consistency with `app_launch`/`files`/
`terminal`.

**Tests:** `host/modebid/tests/session.rs` -- both endpoints return `503`
with the expected reason, `/v1/capabilities` still reports
`session_control: "unsupported"`.

**Swift:** `apps/ios/ModebiUI/Sources/ModebiUI/Features/Desktop/SessionControlsView.swift`
-- shown from `DesktopToolbar`. "Disconnect" button always enabled, calls
`connectionCoordinator.forceDisconnect()` directly (no bridge call).
"Terminate" button rendered disabled with the host's reason string as a
tooltip/caption, driven by `companionCoordinator.capabilities?.sessionControl`
-- never enabled in MVP, but wired to the real capability field rather than
hardcoded, so it flips on automatically if a later version adds real
support. No confirmation dialog needed for a permanently-disabled control;
add one if/when terminate ever becomes real.

**Manual verification:** confirm `/v1/capabilities` on potna reports
`sessionControl: "unsupported"`; confirm the Disconnect button still works
exactly as `ConnectionCoordinator`'s existing reconnect/background tests
already prove. Do not attempt a real logout/lock test against potna's live
desktop.

---

## Exit gate

- `swift test` green for `ModebiCoreTests` (new `ModebiBridgeClientTests`,
  `CompanionCoordinatorTests`) -- needs a session with the Swift toolchain;
  this sandbox doesn't have one, say so rather than claiming it passed.
- `cargo test` green in `host/` including new `tests/session.rs`.
- `python3 scripts/validate_structure.py` clean (add needles for the new
  files, following Track A/B's existing precedent).
- Manual potna walkthrough recorded in `docs/host-compatibility-matrix.md`:
  pair, see discovered apps, launch one, confirm Desktop switch, confirm
  disconnect, confirm `/v1/capabilities` reports `sessionControl:
  "unsupported"`.
- `HANDOFF.md` updated with the same "what this does/doesn't prove" honesty
  pattern Track A's entry used if the Swift side couldn't be compiled in
  the session that writes it.
