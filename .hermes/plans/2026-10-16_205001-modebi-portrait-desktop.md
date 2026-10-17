# Modebi Portrait Desktop Implementation Plan

> **For Hermes:** Use subagent-driven-development skill to implement this plan task-by-task, after the scope decision and capability spike. Planning only in this document; do not change the host display yet.

**Goal:** Make the Ubuntu desktop legible and useful in Modebi's iPhone portrait RDP view, preferably at a portrait-shaped *remote framebuffer* rather than merely scaling a 16:9 physical monitor onto the phone.

**Architecture:** Start at the existing RDP client boundary with a portrait desktop request and check what the actual GNOME Remote Desktop (GRD) *mirrored* session does. Do not assume that asking FreeRDP for a portrait geometry can resize a physical GNOME/Wayland display. If GRD ignores that request, offer a clearly separate, opt-in host-display experiment with strict rollback; never silently resize the physical monitor. Keep the existing scale-to-fit fallback and desktop usability when unsupported.

**Tech Stack:** SwiftUI / ModebiCore, iFreeRDP Objective-C bridge (both native and Linux-cross copies), optional Rust `modebid` capability/API work only if explicitly approved, Ubuntu GNOME/Wayland/GRD, physical iPhone 14 test.

---

## Evidence and scope

- `docs/host-compatibility-matrix.md` records potna as Ubuntu 26.04, GRD screen-share on Wayland, **mirrored** on a real phone; phone currently displayed `Fixed 3840x2160 — scaled to fit, not resized`. Dynamic resize has *not* been attempted. These are historical test results, not a guarantee of support on other hosts.
- `apps/ios/ModebiCore/Sources/ModebiCore/RDP/RDPClient.swift` declares `resize(width:height:)`, but `FreeRDPAdapter.swift` only records the requested viewport in memory; it sends no display-control packet. The diagnostic controller labels the result as fixed.
- `RDPConnectionProfile` has portrait defaults, but `DesktopView.swift` manually constructs a **1280x720** profile, and the Objective-C launcher feeds that profile into the FreeRDP bookmark. On the mirrored physical session, actual negotiated geometry is host-driven; changing these numbers alone might have no visible effect.
- This agent's current shell has no `DISPLAY`/`WAYLAND_DISPLAY`, and `loginctl` reports Bud's seat session inactive while another user's seat session is active. Therefore this is **not** a safe context for a live display-change experiment. No host display command is part of the planning pass.
- A portrait pixel count by itself does not make GNOME touch-native: UI scaling, phone input, app layouts, and the GNOME shell may still be awkward. This feature is a geometry/usability improvement, not a mobile Ubuntu OS conversion.

## Decision gate before implementation

Ask Bud to choose: **A (recommended)** portrait geometry in Modebi's RDP view *without changing the host monitor*, if GRD permits it; or **B** an opt-in resize of the host's actual mirrored desktop/physical monitor while connected. A is safer and should be tried first in either case. B can reflow every host window, affect local users, be rejected by GNOME/monitor, or make the physical display hard to recover. If A is unsupported by mirrored GRD and Bud declines B, retain scaling/zoom and consider GNOME's separate Remote Login virtual display as a future *independent-session* product change; that session may not show apps launched on the physical desktop and must be tested separately.

## Tasks (perform in order; stop at failed gates)

### Task 1 — Read-only host and display compatibility probe
**Files:** Create `docs/portrait-desktop-spike.md`; later update `docs/host-compatibility-matrix.md`.
1. When Bud is present at the host, inspect `loginctl`, `grdctl status`, RDP mode/port, `systemctl --user status gnome-remote-desktop`, and GNOME display capability from the *correct active desktop session*. Capture current monitor IDs, mode, refresh, scaling, and rotation through supported compositor APIs. Do not invoke `xrandr --output` on GNOME Wayland or write Mutter display configuration.
2. Record whether the connected RDP session mirrors physical output (expected on potna), whether the host advertises RDP Display Control (`DISPLAYCONTROL`/`disp`), and which portrait modes, if any, its real output allows. Capture baseline screenshots and restore instructions **before** trial changes. Stop if no verified access to the session or safe local recovery path.
3. Expected: an evidence table with session/server type, actual framebuffer size, advertised capabilities, mode inventory, current monitor geometry, and the owner of the physical desktop. No claim of portrait support yet.

### Task 2 — Prove the smallest client-side path on device
**Files:** Modify `apps/ios/ModebiUI/Sources/ModebiUI/Features/Desktop/DesktopView.swift` only for the chosen portrait profile, if needed; inspect `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/ModebiFreeRDPLauncher.m`, its native mirror `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPLauncher.m`, and `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/RDPSession.mm`; add profile/geometry tests under `apps/ios/ModebiCore/Tests/ModebiCoreTests/`.
1. Write failing tests for portrait profile selection and preserving saved-host dimensions (do not overwrite an explicit user choice). Pick a conservative test geometry such as 720x1280; use even dimensions, bound to the FreeRDP bridge's 64..4096 constraints. Profile selection must use the *real RDP viewport*, not blindly iPhone pixel dimensions or safe-area points.
2. Run `cd apps/ios/ModebiCore && swift test` (or the repo's documented container fallback) to confirm RED; implement minimum profile selection; run again for GREEN. Ensure the Linux-cross and native launcher geometry wiring remains equivalent.
3. Build/install on the real iPhone per `scripts/linux-cross/README.md`; connect to mirrored GRD. Read the diagnostic controller's negotiated `FreeRDP_DesktopWidth/Height` and bitmap size (not just the requested bookmark values); compare phone screenshot and physical monitor. Expected pass: an actual portrait remote framebuffer without disrupting the host monitor. Expected possible failure: GRD retains the physical 3840x2160; log it as unsupported in this mode and keep scale-to-fit.

### Task 3 — Try RDP display-control only if the server supports it
**Files:** `apps/ios/ModebiCore/Sources/ModebiCore/RDP/RDPClient.swift`, `.../RDP/FreeRDPAdapter.swift`, `.../RDP/FakeRDPClient.swift`, `.../Services/ConnectionCoordinator.swift`, `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/` and corresponding `apps/ios/Modebi/RDP/Bridge/` files; tests in `apps/ios/ModebiCore/Tests/ModebiCoreTests/`; extend `scripts/test_rdp_control_bridge.py` for mirror parity.
1. If the connected server negotiates `disp`, inspect the embedded FreeRDP version's `freerdp/client/disp.h` and the live session-thread access path. Do not presume a generic FreeRDP resize API or call its context from the UIKit main thread. First spike one explicit portrait layout request, observing the server's response and actual framebuffer change.
2. RED: adapter/coordinator tests for connect → supported resize, unsupported/server-denied resize, rotation back to landscape, and disconnect/reconnect. GREEN: implement a small bridge API that returns `applied`, `unsupported`, or `failed`, rather than the current no-op `resize`. Keep input-coordinate mapping, bitmap reallocation, cursor alignment, and the resolution label consistent with the *actual* size.
3. Do not send requests on every SwiftUI layout pass; debounce orientation/viewport changes and preserve an explicit user override. On server refusal retain scale-to-fit and an honest `Fixed ...` label. Stop this task entirely if `disp` is unavailable or the server does not apply geometry to mirrored sessions; do not claim success on packet send alone.

### Task 4 — OPTIONAL: actual host-monitor resize, only after Bud opts in
**Files (only if approved):** Create `host/modebid/src/display.rs` and `host/modebid/tests/display.rs`; modify `host/modebid/src/lib.rs`, `host/modebid/src/main.rs`, `shared/api/modebi-openapi.yaml`, `apps/ios/ModebiCore/Sources/ModebiCore/Bridge/{ModebiBridgeClient.swift,ModebiBridgeModels.swift,URLSessionModebiBridgeClient.swift,FakeModebiBridgeClient.swift}`, corresponding coordinator/UI tests, and `docs/security.md`.
1. Investigate supported GNOME/Mutter DisplayConfig DBus operations and test availability under the **actual active logged-in user**. XRandR is not the Wayland control plane; do not use brittle private APIs or privileged host commands as a permanent design. If no supported and safely reversible path exists, stop and mark host resize unsupported.
2. RED: Rust integration tests for explicit authorization, discovered output/mode, permission denied, wrong/inactive session, unsupported portrait mode, concurrent client, timeout, and rollback. Add endpoint/capability only when the implementation is proven; never expose generic shell/DBus commands as an API.
3. GREEN: show the exact affected physical output and mode in the iPhone UI, require an explicit confirmation, snapshot *all* original output configuration, apply a supported mode only, and display a timed **Keep / Revert** prompt. A host-side watchdog must restore the original configuration on timeout, client crash/disconnect, daemon restart where feasible, or failed apply; provide a local manual restore path. Do not rotate the physical screen unless Bud separately asks for that.
4. Prove on the real monitor with Bud present and a second recovery route, then compare physical monitor, iPhone negotiated framebuffer, RDP input mapping, window reflow, and full restore after End/background/reconnect. No auto-resize on connection by default. Document multi-monitor and users sharing the physical session as unsupported until tested.

### Task 5 — Acceptance and compatibility record
**Files:** Update `docs/host-compatibility-matrix.md`, `docs/portrait-desktop-spike.md`, `docs/test-plan.md`, `README.md` for supported modes only.
1. Run `cd host && cargo test --workspace` if host code was touched; `cd apps/ios/ModebiCore && swift test`; `python3 scripts/test_rdp_control_bridge.py` if bridge changed; `python3 scripts/validate_structure.py`; real iOS SDK compile per `scripts/linux-cross/README.md` if iOS code changed.
2. On physical iPhone: connect portrait, rotate to landscape and back, launch Calculator through Home and verify visibility, tap across corners, use keyboard and trackpad, background/foreground and End, verify local desktop remains usable and any changed resolution is restored. Note that the separate background reconnect fix in the dirty working tree is unverified on-device; do not assume that code has been committed or stabilized.
3. Record requested and actual size, whether `disp` negotiated, whether host monitor changed, device model, server/session mode, proof screenshots/logs, and a fallback screenshot. Acceptance for A requires a genuinely portrait RDP framebuffer *without* altering physical output. Acceptance for B additionally requires local-monitor consent and deterministic rollback. A scale-only visual presentation must be labeled as such, not called a resized host desktop.

## Risks / exclusions

- The working tree already has unrelated modifications (`HANDOFF.md`, `RootView.swift`, compatibility matrix, and background-assertion files). Do not revert or bundle them into this feature; inspect diff before touching overlapping docs and stage only feature files.
- No privileged host action, monitor rotation, service restart, or package install until Bud chooses B and is ready to recover the desktop locally.
- GNOME Remote Login (independent virtual session) could offer a portrait virtual display, but app-launch visibility against the mirrored desktop cannot be assumed; treat it as a separate follow-on spike, not a silent replacement of the MVP.
- Do not promise that 9:16 alone creates touch-friendly app interfaces; keep Modebi's native Home/Files/Terminal experience as the primary mobile surface.

**Open question for Bud:** Should Modebi only reshape the remote view (recommended, no physical monitor disturbance), or is it acceptable to temporarily reshape the actual Ubuntu monitor during a session, with a clear confirmation and automatic rollback?
