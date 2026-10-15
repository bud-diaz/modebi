# Modebi Parallel Completion Plan (Claude + Codex)

> Companion to `docs/2026-10-12_003519-modebi-mvp-implementation-plan.md`.
> That plan defines *what* Phases 0-6 are. This doc reorders the remaining
> work into tracks that two agents (Claude, Codex) can run **at the same
> time without colliding**, based on the 2026-10-15 audit:
>
> - Phase 0: done. Phase 1: done (RDP viability proven on-device).
> - Phase 2: Task 2.1 done; 2.2, 2.3 (real), 2.4 not done.
> - Phase 3: 3.1, 3.2, 3.4 done; 3.3, 3.5, 3.6, 3.7 not done.
> - Phase 4, 5, 6: not started.

## Why these two tracks are safe to parallelize

Track A touches only `apps/ios/ModebiCore` and `apps/ios/ModebiUI`, building
against the already-complete `RDPClient`/`FakeRDPClient` fakes — it does not
need a real companion. Track B touches only `host/modebid`, building against
the already-frozen `shared/api/modebi-openapi.yaml` contract — it does not
need the iOS app. Neither track edits the other's files. The only shared
artifact is the OpenAPI contract, which is frozen for the duration (see Sync
rule below).

**Mechanics:** since both agents work in the same checkout, give each track
its own branch (`track-a-ios-shell`, `track-b-rust-companion`) off `main`, or
put one of them in a separate git worktree. Merge both back to `main` when
each track's tasks pass their own verification; there should be no file-level
conflicts given the split above.

**Sync rule:** if either track discovers the OpenAPI contract needs to change
(new field, new endpoint shape), stop and reconcile both branches before
continuing — don't let Track A's bridge client and Track B's real endpoint
drift apart silently.

---

## Track A — iOS shell completion (suggested: Claude)

Rationale for assignment: Claude already built `ModebiCore`/`ModebiUI`, the
`ConnectionCoordinator`, and has the live device-testing context (potna,
`xtool install`, physical iPhone) from the Phase 1 work — continuity matters
here since the next tasks plug directly into that lifecycle code.

### A1. Task 2.2 — Onboarding and host setup
- Create `apps/ios/ModebiUI/Sources/ModebiUI/Features/Onboarding/OnboardingView.swift`
- Create `.../Features/Hosts/HostSetupView.swift`
- Create `.../Features/Hosts/ConnectionTestView.swift`
- Wire to existing `HostProfileStore`/`KeychainCredentialStore` (already done, tested).
- Verification: unit test invalid-host inline error; fake-profile path reaches Home. Build with `swift build`/`swift test` on Linux (ModebiUI doesn't need Darwin-only APIs for this).

### A2. Task 2.3 — Real Home grid
- Expand the current 61-line `HomeView.swift` stub into the planned `AppGridView`, `HomeDockView`, `ModebiAppIcon`.
- Home must work with **no companion** (Desktop/Settings visible, host-app rows show "Pair Modebi Host to unlock") — use a fake/absent companion state, no dependency on Track B.
- Verification: fake app list renders; no-companion state renders correctly.

### A3. Task 2.4 — Keyboard and trackpad toolbar
- Create `.../Features/Desktop/KeyboardToolbar.swift`
- Create `.../Features/Desktop/VirtualTrackpadView.swift`
- Create `apps/ios/ModebiCore/Sources/ModebiCore/RDP/RDPKeyboardShortcut.swift` (currently only inline shortcut handling exists in `RDPModels`/`RDPClient` — promote to its own type per plan).
- Verification: `FakeRDPClient` records shortcut events; controls stay 44pt+ tappable (device check deferred to Track A/B convergence, see Phase 4 below).

**Track A exit gate:** `python3 scripts/validate_structure.py` clean, `swift test` green on Linux for ModebiCore/ModebiUI, and Phase 2's own verification steps from the implementation plan all pass.

---

## Track B — Rust companion completion (suggested: Codex)

Rationale for assignment: this is a clean, self-contained, contract-driven
surface with no Swift/device history to inherit — good fit for a fresh agent
working from `shared/api/modebi-openapi.yaml` and `docs/security.md` alone.

### B1. Task 3.3 — Real pairing
- Create `host/modebid/src/pairing.rs`, `host/modebid/src/auth.rs` updates.
- Replace `MODEBI_DEV_TOKEN` env-var path with: `modebi pair` CLI prints one-time code → iOS submits code → server returns long random bearer token → code expires after 5 min or first use.
- Create `host/modebid/tests/pairing.rs`: expired code rejected, code not reusable, token required after pairing.

### B2. Task 3.5 — App launching
- Create `host/modebid/src/launch.rs`.
- `POST /v1/apps/{id}/launch`, preferring `gtk-launch <desktop-id>`, allowlisted to IDs `apps.rs` already discovered (never run arbitrary strings).
- Update `/v1/capabilities` so `app_launch` reflects real support instead of the current `"planned"` stub.
- Create `host/modebid/tests/launch.rs`.
- Manual verification on potna: launch Nautilus/Terminal, confirm it appears in the RDP-visible session; record outcome in `docs/host-compatibility-matrix.md`.

### B3. Task 3.6 — Files API
- Create `host/modebid/src/files.rs`: list directory, read text file with size limit, path-traversal rejection, rooted at `$HOME` by default.
- Rust tests for traversal rejection.

### B4. Task 3.7 — Terminal API
- Create `host/modebid/src/terminal.rs`: one PTY session over WebSocket, clear disconnect semantics, warning gate behind pairing.
- Manual verification: run `pwd`, `ls`, `uname -a` from a raw WebSocket client (iOS terminal view is Track A/Phase-4 scope, not this track).

**Track B exit gate:** `cargo test` green in `host/`, `/v1/capabilities` reports real (not `"planned"`) support flags, manual potna verification recorded in the compatibility matrix.

---

## Optional Track C — Bridge client against mocks (either agent, lower priority)

Task 4.1 (`ModebiBridgeClient`, `ModebiBridgeModels`) can start in parallel with A and B because it's designed to be tested against a mock `URLProtocol`, not a live host — it only needs the frozen OpenAPI contract. Worth doing only if a third agent-slot is available; otherwise fold it into Track A once A1-A3 land, since it's iOS-side code.

---

## After A + B converge: Phase 4 (serialized, needs both tracks' real output)

These cannot start meaningfully until Track B's real pairing/launch endpoints exist — testing against stubs here would just be theater:

1. **4.1** `ModebiBridgeClient` wired to the real companion (if not already done as Track C).
2. **4.2** Pairing UI (`PairHostView`) against Track B's real `modebi pair` flow.
3. **4.3** Wire app discovery/launch to the Home grid (`HostAppLauncher`), using Track A's real `AppGridView` and Track B's real `/v1/apps/{id}/launch`.
4. **4.4** Session controls (`SessionControlsView` + `host/modebid/src/session.rs`) — the one task touching both iOS and Rust in the same step, so do it last and single-threaded.

Device verification for all of Phase 4 happens on potna via the proven `apps/ios/ModebiLinuxApp` / `xtool install` path (not the still-blocked t640/XcodeGen path).

## Then: Phase 5 (packaging) — can start partially early, low priority

`.deb` packaging (5.1) only needs *some* real companion to exist, not the finished one — could start as soon as Track B lands 3.3, in parallel with Phase 4. The iOS build-runbook tasks (5.2/5.3) are largely already satisfied by the Linux-cross path; treat them as "mostly done, revisit only if App Store signing is needed."

## Finally: Phase 6 (e2e/dogfood) — strictly last

Needs Phase 4 fully closed. Run the Task 6.2 user-journey script and Task 6.3 dogfood comparison only after that.

---

## Suggested order of operations

1. Start Track A (Claude) and Track B (Codex) now, in parallel, on separate branches.
2. Each track self-verifies per its exit gate above before merging to `main`.
3. Merge both; resolve only if the Sync rule was triggered.
4. Run Phase 4 tasks 4.1-4.3 (can still be split: 4.1/4.3 iOS-heavy, 4.2 needs both sides) then 4.4 single-threaded.
5. Phase 5 packaging in parallel with step 4 once 3.3 exists.
6. Phase 6 last.
