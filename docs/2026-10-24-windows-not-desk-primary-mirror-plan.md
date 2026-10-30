# Windows Not-Desk Primary-Mirror Implementation Plan

> **For Hermes:** Use `subagent-driven-development` to execute this plan task-by-task. This document is a plan only: it changes no Windows display configuration, server, iPhone build, installer, or release asset.

**Goal:** On a Windows GNOMAD host, make Not-Desk request a phone-sized RDP *stream* that mirrors the current primary desktop, without creating an extended/indirect display and without changing the physical monitor’s configured resolution, orientation, primary flag, or layout.

**Architecture:** The existing Windows desktop server already captures the primary monitor through DXGI and injects input through `SendInput`. Add a short-lived, authenticated “desktop session request” made by the iPhone immediately before it opens RDP. It carries the selected Not-Desk size and tells the Windows server to expose a scaled primary-mirror framebuffer for the one permitted RDP connection. DXGI continues to capture the real primary monitor at native dimensions; a host-side transform emits a requested-size RDP framebuffer and maps its input coordinates back to the captured primary rectangle. The host restores its ordinary native-size mirror state on disconnect, expiry, failed connection, and daemon restart.

**Tech stack:** Rust (`gnomadd`, Axum, IronRDP, DXGI Desktop Duplication, Win32 `SendInput`), OpenAPI, Swift (`GnomadCore`, `GnomadUI`), Objective-C++ FreeRDP bridge, Windows 10/11 physical test host, iPhone, Windows CI, `cargo test`, `swift test`, Python repository checks.

---

## Product decision and non-goals

### What this mode is

- The Windows PC monitor remains the live primary desktop. GNOMAD captures it and sends a **separately sized encoded RDP image** to the phone.
- The phone and the Windows monitor show the same desktop. A phone interaction is injected into the corresponding point on the primary monitor.
- The selected Not-Desk preset (`classic`, `balanced`, `tall`, or `fillScreen`) determines the *remote RDP framebuffer request*, not the Windows monitor mode.
- The renderer must preserve aspect ratio. It may add neutral letterbox/pillarbox bars; it must not stretch the Windows desktop or invent a separate desktop.
- The iPhone must label the state truthfully as **“Windows primary mirror”** and show the actual primary size plus the negotiated stream size.

### Explicit non-goals

- No Indirect Display Driver, virtual monitor, extended desktop, virtual-primary promotion, `SetDisplayConfig`/`ChangeDisplaySettingsEx`, monitor rotation, `SetThreadDesktop`, display-driver installation, or scheduled SYSTEM helper.
- No alteration of the physical primary monitor’s resolution, scaling, orientation, brightness, refresh rate, window positions, or user configuration.
- No claim that a portrait remote framebuffer produces a portrait Windows workspace. A landscape primary shown in a portrait phone framebuffer will normally be letterboxed; this is acceptable only if real-device usability proves it useful.
- No reuse of Linux `/v1/display/mode` semantics. That endpoint controls GNOME Remote Desktop’s display topology and remains Windows-unsupported.
- No multi-client support. Existing one-phone-at-a-time behavior remains the safety boundary.

## Current evidence and key constraint

- The Windows server selects the physical primary output through DXGI (`host/gnomadd/src/desktop_server/capture.rs:52-76`) and currently reports that output’s width/height directly to IronRDP (`desktop_server/mod.rs:161-177`).
- The capture loop emits `DisplayUpdate::Resize` only when the physical monitor changes (`capture.rs:178-225`), while input maps session pixels directly to the captured `OutputInfo` (`desktop_server/input.rs:36-55`). A requested mirror size therefore cannot be added by changing only `RdpServerDisplay::size`; frame rectangles and input mapping must change together.
- `GnomadAppState` already resolves a per-host Not-Desk size and sets it on the outgoing FreeRDP profile (`apps/ios/GnomadUI/Sources/GnomadUI/App/GnomadAppState.swift:116-130`). Those dimensions presently do not reach the Windows server.
- The companion pairing contract and token store already exist; Windows pairing also stores GNOMAD-managed RDP credentials and certificate pins (`GnomadCore/.../Services/CompanionCoordinator.swift:93-122`). The new pre-connect request must use this existing bearer token and must not expose a second unauthenticated port.
- The current desktop server API reports `desktopServer: supported` but does not model a requested stream mode (`host/gnomadd/src/lib.rs:196-349`).

## Feasibility gate: do this before committing to product behavior

A scaled primary mirror avoids display-driver risk, but it cannot give a landscape Windows desktop the same usable portrait workspace as an actual virtual portrait display. It may be a good fallback for remote control, or it may be too letterboxed to call Not-Desk.

**Gate:** Build the bounded spike in Task 1 and test it on the target Windows PC and iPhone before implementing setup UI or documenting it as a feature. Continue only if all of the following are true:

1. The RDP server accepts a requested logical framebuffer independent of the physical output, and FreeRDP displays it without renegotiation failure.
2. A captured primary frame can be aspect-fit into the requested size at usable latency/CPU, without stretching.
3. Pointer/touch locations map to the correct primary-screen positions after scaling and bars are excluded from interaction.
4. Disconnect/reconnect leaves the physical monitor’s mode and topology byte-for-byte unchanged.
5. Bud judges the actual portrait-phone experience useful despite any bars. If not, stop with evidence and retain ordinary Windows Desktop mode; do **not** substitute a virtual-monitor driver or physical-display mutation.

---

## Task 1: Isolate the mirror transform and prove the IronRDP size seam

**Objective:** Establish whether a logical RDP framebuffer can differ from the DXGI primary output, and create testable pure geometry before changing the host API.

**Files:**
- Create: `host/gnomadd/src/desktop_server/mirror_geometry.rs`
- Create: `host/gnomadd/tests/windows_primary_mirror.rs`
- Modify: `host/gnomadd/src/desktop_server/mod.rs`
- Inspect only: the resolved local `ironrdp-server` crate source used by `host/gnomadd/Cargo.lock`

1. Write failing Rust tests for a pure `MirrorGeometry::aspect_fit(source, target)`:
   - `1920×1080` into `720×1560` yields a centered `720×405` content rectangle and vertical bars.
   - an equal-aspect target uses the entire frame.
   - an invalid/zero/over-`u16` size is rejected.
   - `map_input(x:y:)` maps the content rectangle’s corners to the source bounds, and returns `None` for bar coordinates.
2. Run:
   ```bash
   cargo test -p gnomadd --test windows_primary_mirror
   ```
   Expected: fail because the geometry type does not exist.
3. Add `MirrorGeometry`, `MirrorSize`, and a deterministic integer rounding policy. Keep source and target dimensions non-zero, even, and within the existing iOS bridge’s `200...4096` request bound. Use aspect-fit, not crop or stretch.
4. Re-run the focused test. Expected: pass.
5. Read the exact IronRDP version pinned in `Cargo.lock` and prove, in a small `#[cfg(windows)]` experiment or a source-level compile test, that `RdpServerDisplay::size()` can report a logical `DesktopSize` while updates use the same logical coordinate system. Do not guess an undocumented IronRDP negotiation hook. Record the exact API/trait behavior in a comment beside the test.
6. If this compile/runtime spike proves IronRDP always forces display dimensions to the DXGI dimensions, stop the plan here and record the failure in `docs/host-compatibility-matrix.md`; no display APIs or driver work are authorized by this plan.
7. Commit:
   ```bash
   git add host/gnomadd/src/desktop_server/mirror_geometry.rs host/gnomadd/src/desktop_server/mod.rs host/gnomadd/tests/windows_primary_mirror.rs
   git commit -m "test: prove Windows primary mirror geometry"
   ```

## Task 2: Define an authenticated, expiring desktop-session API contract

**Objective:** Add a narrowly scoped API that sends the already-selected Not-Desk size to a Windows GNOMAD server before RDP connects.

**Files:**
- Modify: `shared/api/gnomad-openapi.yaml`
- Modify: `host/gnomadd/src/lib.rs`
- Modify: `host/gnomadd/tests/api_contract.rs` (or the existing route/API test file; locate it before editing)
- Modify: `apps/ios/GnomadCore/Sources/GnomadCore/Bridge/GnomadBridgeModels.swift`
- Modify: `apps/ios/GnomadCore/Sources/GnomadCore/Bridge/GnomadBridgeClient.swift`
- Modify: `apps/ios/GnomadCore/Sources/GnomadCore/Bridge/FakeGnomadBridgeClient.swift`
- Test: `apps/ios/GnomadCore/Tests/GnomadCoreTests/GnomadBridgeModelsTests.swift` (create if no bridge-model test file exists)

1. Add failing host/API tests for `POST /v1/desktop/session`, bearer-authenticated, with this wire contract:
   ```json
   { "mode": "primary_mirror", "width": 720, "height": 1560 }
   ```
   Successful Windows response:
   ```json
   {
     "status": "ready",
     "mode": "primary_mirror",
     "sourceWidth": 1920,
     "sourceHeight": 1080,
     "streamWidth": 720,
     "streamHeight": 1560,
     "expiresAt": "RFC-3339 timestamp"
   }
   ```
   Errors: `401` for missing/bad token, `400` for malformed/invalid sizes, `409` for an active RDP connection or unconsumed request, and `503` when Windows desktop capture is unavailable.
2. In OpenAPI, document that this configures only the next GNOMAD desktop-server connection, expires after 30 seconds, and never changes Windows display settings. Do not alter `/v1/display/mode` wording or schemas for Windows.
3. Implement host request/response types with `serde(rename_all = "camelCase")`; use an enum rather than free-form strings. Validate portrait requests (`width < height`), even dimensions, and `200...4096` on each side.
4. Implement Swift Codable request/response models and a `prepareDesktopSession` method on `GnomadBridgeClient`. Extend the fake client with captured requests and configured results.
5. Write Swift tests that old host capability responses still decode and that the new response/request encode exactly to the documented camelCase JSON.
6. Run:
   ```bash
   cargo test -p gnomadd
   cd apps/ios/GnomadCore && swift test --filter GnomadBridgeModelsTests
   ```
   Expected: all pass.
7. Commit:
   ```bash
   git add shared/api/gnomad-openapi.yaml host/gnomadd apps/ios/GnomadCore
   git commit -m "feat: add Windows primary-mirror session contract"
   ```

## Task 3: Store only one bounded next-session request on the Windows host

**Objective:** Ensure the pre-connect request cannot leak across users, hosts, sessions, reconnects, or daemon restarts.

**Files:**
- Create: `host/gnomadd/src/desktop_server/session_request.rs`
- Modify: `host/gnomadd/src/desktop_server/mod.rs`
- Modify: `host/gnomadd/src/lib.rs`
- Test: `host/gnomadd/tests/windows_primary_mirror.rs`

1. Write failing tests for an in-memory `PendingMirrorRequest` store:
   - only one pending request exists;
   - an exact valid request is consumed once by an accepted RDP connection;
   - requests expire after 30 seconds using an injected clock;
   - a new request replaces an unconsumed request only while no RDP session is live;
   - disconnect clears the active mirror request;
   - no request means the server uses its existing native primary-mirror behavior.
2. Implement the store inside `DesktopServerService`, not in a process-global static and not on disk. It must be cleared when `run_one_generation` restarts due to credential rotation or listener failure.
3. Wire `POST /v1/desktop/session` to the store only when `desktopServer.status == supported`. Its response must expose the actual source dimensions captured at request time and the accepted stream dimensions.
4. Bind request consumption to `SingleSessionGuard.on_accept` / the display handler creation path so a stale request cannot affect a later connection. If IronRDP cannot expose a safe per-connection hook, make the server reject the request instead of using a race-prone global.
5. Run focused Windows-target tests where possible and the portable host suite:
   ```bash
   cargo test -p gnomadd --test windows_primary_mirror
   cargo test -p gnomadd
   ```
6. Commit:
   ```bash
   git add host/gnomadd/src/desktop_server host/gnomadd/src/lib.rs host/gnomadd/tests/windows_primary_mirror.rs
   git commit -m "feat: scope Windows mirror sizing to one session"
   ```

## Task 4: Transform DXGI frames into a logical mirror framebuffer

**Objective:** Emit the requested-size RDP image while continuing to capture the native Windows primary display unchanged.

**Files:**
- Modify: `host/gnomadd/src/desktop_server/capture.rs`
- Modify: `host/gnomadd/src/desktop_server/mirror_geometry.rs`
- Modify: `host/gnomadd/src/desktop_server/mod.rs`
- Test: `host/gnomadd/tests/windows_primary_mirror.rs`

1. Write failing deterministic tests using synthetic BGRX buffers (no real DXGI):
   - native-size mode returns source-space rectangles unchanged;
   - scaled mode produces a full logical frame of exactly `streamWidth × streamHeight` with bars in a fixed neutral color;
   - source corner colors land at the correct fitted-content positions;
   - generated `BitmapUpdate` rectangles never exceed the logical desktop bounds;
   - physical output size changes discard the old transform, recreate buffers, and send one correct logical resize/update sequence.
2. Implement a `MirrorFrameTransformer` operating on BGRX frame data. Start with a full-frame path for scaled sessions—correctness before dirty-rectangle optimization. Preserve the existing dirty-rectangle fast path for native-size ordinary Desktop sessions.
3. The transform must use one `MirrorGeometry` instance shared by capture and input. Do not independently compute scaling ratios in `capture.rs` and `input.rs`.
4. Update `DuplicationDisplay::size()` to return logical stream size for a consumed request and native `OutputInfo` size otherwise. Ensure every emitted `DisplayUpdate::Bitmap` and `DisplayUpdate::Resize` uses that same coordinate system.
5. Add structured logs that record source size, requested stream size, fitted content rectangle, and whether native or scaled mode was selected. Never log credentials, bearer tokens, pairing codes, or full endpoint addresses.
6. Run:
   ```bash
   cargo fmt --check --all
   cargo test -p gnomadd --test windows_primary_mirror
   cargo test --workspace
   ```
7. Commit:
   ```bash
   git add host/gnomadd/src/desktop_server/capture.rs host/gnomadd/src/desktop_server/mirror_geometry.rs host/gnomadd/src/desktop_server/mod.rs host/gnomadd/tests/windows_primary_mirror.rs
   git commit -m "feat: scale Windows primary mirror for Not-Desk"
   ```

## Task 5: Map touch and mouse input through the same transform

**Objective:** Make phone input hit the correct coordinates on the unchanged Windows primary display, and make bars safe no-ops.

**Files:**
- Modify: `host/gnomadd/src/desktop_server/input.rs`
- Modify: `host/gnomadd/src/desktop_server/mod.rs`
- Test: `host/gnomadd/tests/windows_primary_mirror.rs`

1. Write failing tests for `MirrorGeometry` input conversion:
   - upper-left and lower-right content pixels map to primary monitor bounds;
   - center maps to the primary center within one rounding pixel;
   - bar locations yield no absolute pointer injection;
   - direct RDPEI contacts use the same mapping as absolute mouse fallback;
   - ordinary native-size sessions retain their current mappings exactly.
2. Change `SendInputHandler` and `Injector` construction to receive the shared source/output rectangle plus optional mirror geometry. Do not query a monitor mode again for each pointer event.
3. For move/tap/touch on a bar, do nothing—do not clamp to an edge, which would cause accidental clicks. Release/cleanup events still clear any already-active touch contacts.
4. Validate that `MOUSEEVENTF_VIRTUALDESK` mapping remains correct when the physical primary is not at `(0,0)` in the Windows virtual desktop.
5. Run focused and full host tests:
   ```bash
   cargo test -p gnomadd --test windows_primary_mirror
   cargo test --workspace
   ```
6. Commit:
   ```bash
   git add host/gnomadd/src/desktop_server/input.rs host/gnomadd/src/desktop_server/touch.rs host/gnomadd/src/desktop_server/mod.rs host/gnomadd/tests/windows_primary_mirror.rs
   git commit -m "fix: map Windows mirror input through stream geometry"
   ```

## Task 6: Request Windows mirror preparation from the iPhone connection flow

**Objective:** Have the phone prepare the Windows host before Not-Desk RDP begins, with a safe fallback to ordinary native mirror behavior.

**Files:**
- Modify: `apps/ios/GnomadCore/Sources/GnomadCore/Services/CompanionCoordinator.swift`
- Modify: `apps/ios/GnomadCore/Tests/GnomadCoreTests/CompanionCoordinatorTests.swift`
- Modify: `apps/ios/GnomadUI/Sources/GnomadUI/App/GnomadAppState.swift`
- Add/modify narrow pure tests under `apps/ios/GnomadCore/Tests/GnomadCoreTests/`

1. Write failing coordinator tests:
   - a paired Windows host with `desktopServer == "supported"` posts one `.primaryMirror` request using `NotDeskPortraitPreset.notDeskRequestSize`;
   - Linux still uses existing `prepareDisplay` and `/v1/display/mode` behavior;
   - unsupported/old Windows hosts do not make the new call and proceed with normal Desktop rather than failing the whole connection;
   - a network/API failure shows a truthful “Not-Desk mirror unavailable; connecting at primary size” message and launches normal Desktop only after the user’s existing connection flow permits it;
   - the actual response dimensions are retained as session state for UI disclosure, but are not saved as a permanent monitor configuration.
2. Implement a platform-aware coordinator method (for example, `prepareNotDesk(for:requestedSize:)`) that selects the Linux or Windows backend based on decoded `HostPlatform` plus capabilities. Keep it out of SwiftUI views.
3. In `GnomadAppState.prepareDisplay(for:)`, return a richer preparation result rather than a bare Bool if necessary: `native`, `linuxPhoneDisplay`, or `windowsPrimaryMirror(streamSize:)`. Use it to set the outgoing FreeRDP target size only when the host accepted the Windows stream request.
4. Retain the current Not-Desk dimension resolver and host-identity guard. Do not repurpose `HostProfile.preferredWidth`/`preferredHeight`; those remain ordinary Desktop preferences.
5. Ensure session end clears only client-side ephemeral disclosure state. The host expiry/disconnect logic is authoritative.
6. Run:
   ```bash
   cd apps/ios/GnomadCore && swift test --filter CompanionCoordinatorTests
   cd apps/ios/GnomadCore && swift test
   ```
7. Commit:
   ```bash
   git add apps/ios/GnomadCore apps/ios/GnomadUI
   git commit -m "feat: prepare Windows primary mirror before Not-Desk"
   ```

## Task 7: Make the UI honest and platform-aware

**Objective:** Let a user select Not-Desk on a supported Windows host without implying an extended desktop or physical display resize.

**Files:**
- Modify: `apps/ios/GnomadUI/Sources/GnomadUI/Features/Setup/SetupScreen.swift`
- Modify: `apps/ios/GnomadUI/Sources/GnomadUI/Features/Machines/MachinesScreen.swift` or the actual active session/status view discovered during implementation
- Modify: `apps/ios/GnomadUI/Sources/GnomadUI/App/GnomadAppState.swift`
- Modify/create UI-model tests only where logic can stay outside SwiftUI

1. Keep the existing portrait-preset picker for Windows only when both `hostPlatform == .windows` and `desktopServer == "supported"`; it should remain governed by Linux display capability for Linux.
2. Add concise copy beneath the Windows option:
   > Mirrors your PC’s primary screen at a phone-sized stream. Your monitor stays unchanged; this is not a separate Windows desktop.
3. While connected, show: `Primary 1920 × 1080 → phone stream 720 × 1560` (using actual host response values). If bars are present, explain on first use that they preserve the PC screen’s shape.
4. Do not call this “Phone Display,” “virtual display,” “extended,” or “resized primary display.” Use **Not-Desk · Primary Mirror**.
5. Ensure the UI does not offer a Windows setting when the desktop server is unsupported, pairing has expired, or the host reports secure-desktop/capture failure.
6. Perform the documented Linux iOS cross-build/typecheck from `scripts/linux-cross/README.md`; do not claim visual validation until the iPhone test in Task 9.
7. Commit:
   ```bash
   git add apps/ios/GnomadUI
   git commit -m "feat: describe Windows Not-Desk primary mirror"
   ```

## Task 8: Preserve restart, security, package, and CI boundaries

**Objective:** Prevent a runtime-only feature from accidentally changing installer behavior or weakening the host boundary.

**Files:**
- Modify: `docs/windows-host.md`
- Modify: `docs/security.md`
- Modify: `docs/host-compatibility-matrix.md` only with observed facts after Task 9
- Modify: `.github/workflows/host-windows.yml` if a Windows test target needs wiring
- Modify: `scripts/validate_structure.py` / repository tests only if a new tracked source contract requires it

1. Add host/API tests proving the new route still requires the existing companion bearer token and does not change firewall ports, Windows task behavior, bind configuration, credentials, or TLS pinning.
2. Add a restart test proving no requested stream size survives process restart, listener failure, RDP disconnect, or pairing-credential rotation.
3. Update `docs/windows-host.md` to state the exact behavior and secure desktop limit. State that stream resizing does not alter monitor configuration and may display bars.
4. Update `docs/security.md` with the expiry, single-session rule, token authentication, and no-persistence guarantee. Do not put pairing codes, test IPs, or credentials in documentation.
5. Make Windows CI run the host geometry/session tests on `windows-latest`; retain Linux workspace and Python checks.
6. Run:
   ```bash
   cargo test --workspace
   /usr/bin/python3 -m pytest scripts/tests -q
   python3 scripts/validate_structure.py
   git diff --check
   ```
7. Commit:
   ```bash
   git add docs .github scripts host/gnomadd
   git commit -m "docs: document Windows Not-Desk primary mirror limits"
   ```

## Task 9: Real Windows + iPhone acceptance gate

**Objective:** Verify behavior on a real Windows 10/11 host and iPhone before release or compatibility claims.

**Files:**
- Modify after observation only: `docs/host-compatibility-matrix.md`
- Optionally add sanitized test evidence to `docs/` only if Bud approves retaining it

1. Before installing a test build, record a read-only baseline on the Windows host:
   - primary monitor identity, resolution, scale, orientation, and virtual-desktop topology;
   - current `GNOMAD` task and firewall rule;
   - current native GNOMAD Desktop connection behavior.
   Do not change display settings.
2. Build/install the Windows MSI only after its existing packaging checks pass. Install the iPhone build via the project’s documented `xtool` workflow. Use a LAN or Tailscale test path—never expose the RDP port publicly.
3. For each preset (`classic`, `balanced`, `tall`, and `fillScreen` if available), start a fresh Not-Desk session and capture:
   - returned source/stream sizes;
   - visual aspect fit (no stretching);
   - touch on all four fitted-content corners, center, drag, scroll, keyboard, and direct-touch fallback;
   - tap behavior in bars (must do nothing);
   - first-frame time, sustained frame rate/latency, and host CPU;
   - physical monitor topology/mode before, during, and after the session.
4. Test disconnect, background/reconnect, re-pair (credential rotation), daemon restart, Windows reboot/login task, an ordinary Desktop session after Not-Desk, and a secure-desktop/UAC prompt. Confirm the physical monitor remains unchanged in every case.
5. **Product gate:** Bud decides whether the full-primary letterboxing is useful enough to ship as Not-Desk. If it is not, mark Windows primary mirror as a tested fallback/prototype in the compatibility matrix and do not market it as portrait desktop support.
6. Update the compatibility matrix with exact observed Windows edition/build, monitor mode, stream mode, results, and known limitations. Do not write “supported” based solely on unit or CI tests.

---

## Acceptance criteria

- A Windows Not-Desk connection uses an authenticated, expiring, one-session request to select a logical RDP stream size; normal Desktop retains native primary-size behavior.
- GNOMAD does not create, extend, rotate, promote, or alter any Windows display. The physical monitor configuration is unchanged before/during/after every tested session.
- The host never stretches primary desktop content. Aspect-fit bars are non-interactive; content-space touch/mouse mapping is correct for both mouse fallback and RDPEI touch.
- Failed, expired, unsupported, or raced preparation cannot leak a requested size into a later connection; it falls back safely to ordinary primary mirroring.
- Existing pairing credentials, TLS pinning, local/VPN network restrictions, one-client guard, firewall scope, and secure-desktop limitations remain intact.
- Rust host tests, Swift Core tests, Windows CI, repository tests, structure validation, and a real Windows+iPhone acceptance run pass before any release claim.

## Risks and stop conditions

| Risk | Response |
| --- | --- |
| IronRDP cannot safely serve a logical size distinct from physical DXGI output | Stop at Task 1; preserve existing native mirror. Do not add a driver or display mutation as a substitute. |
| Portrait target creates unacceptable letterboxing | Treat this as product evidence, not a rendering defect. Do not claim portrait workspace support; keep a native primary-mirror option or stop. |
| Resampling causes high CPU/latency | Measure full-frame scaled path first; optimize dirty-rect transform only after correctness and only if profiling justifies it. |
| Input mapping is wrong | Block release. Bars must be inert and all content coordinate tests must pass on a real device. |
| Pending request races with pairing/reconnect | Make it memory-only, expiring, one-shot, and atomically consumed before session creation. Reject ambiguous states. |
| Secure desktop interrupts DXGI | Preserve current honest unsupported/retry behavior; never claim UAC/lock-screen control. |

## Out of scope follow-up (requires a new plan and explicit approval)

A separate Windows virtual portrait workspace would require a display-driver/Indirect Display Driver or intentional physical monitor changes. That has materially different install, security, recovery, Windows-signing, and support obligations. It is explicitly excluded from this primary-mirror plan.
