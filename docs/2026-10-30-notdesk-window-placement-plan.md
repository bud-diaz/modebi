# Not-Desk window placement: Super+Shift+Right button + automatic correction — implementation plan

**Status: planned, not yet implemented.** Written during a planning session on 2026-10-30;
see `HANDOFF.md`'s entry of the same date for how this was arrived at and what to do first
in a fresh session. This doc is the full plan a new session should execute from — it does
not need to redo the exploration that produced it.

## Context

GNOMAD's Linux "Not-Desk" (Phone Display) feature extends the host's GNOME desktop with a
second virtual monitor (`Meta-0`) sized for the phone. New windows — whether launched from
the physical dock, the phone's own dock, or GNOMAD's own iOS Home-grid app launcher
(`gtk-launch` via the companion API) — don't reliably land on the phone's monitor. A GNOME
Shell extension (`gnomad-dock-placement@gnomad`) was built to correct this via a fragile
dock-click-to-window correlation, but per `HANDOFF.md` and
`docs/phone-display-window-placement-investigation.md`, that correction logic has **never
been confirmed working live** — and a later, careful investigation couldn't even reproduce
the original misplacement under controlled conditions. Meanwhile `Super+Shift+Right`
(GNOME's built-in "move focused window to the monitor on the right") is a proven, working
manual fix.

Bud wants both fixed — this is a feature he specifically wants to demo:
1. A manual, always-reliable fallback: a new on-screen button that sends `Super+Shift+Right`.
2. The automatic case actually working — and broadened beyond the original scope: **any**
   newly created normal window should land on the phone's monitor while Not-Desk is active,
   not just dock-clicked ones. This directly covers the case the old design could never
   reach at all (GNOMAD's own companion-launched apps, which have no dock click to
   correlate against).

This deliberately overrides an explicit recommendation in
`docs/phone-display-window-placement-investigation.md` ("no global `window-created` mover
... don't move every new window merely because Phone Display is enabled") — noted there as
a safety-first default during investigation, not a permanent constraint. Bud's instruction
here supersedes it, and it also removes the extension's dependency on undocumented Ubuntu
Dock internals (`dashtodockContainer`, private `monitorIndex`), which was already flagged as
version-fragile.

## Part A — automatic correction: simplify `gnomad-dock-placement@gnomad` to an unconditional policy

**Files:** `host/gnome-shell/gnomad-dock-placement@gnomad/extension.js`,
`host/gnome-shell/gnomad-dock-placement@gnomad/placement.js`,
`host/gnome-shell/gnomad-dock-placement@gnomad/metadata.json` (its `"description"` field
currently reads "Opt-in correction for new windows opened from Ubuntu Dock..." — becomes
actively false under the new policy; update it),
`scripts/tests/test_dock_placement.mjs`, `docs/dock-relative-placement.md`.

**New policy, decided fresh at every new window's `first-frame`** (keep the existing
`window-created` → wait-for-`first-frame` structure — this is *why* pre-existing windows are
never touched, and why app/monitor identity is reliable):
1. Ask Mutter live: does a monitor on connector `Meta-0` exist right now
   (`MonitorManager.get_monitor_for_connector('Meta-0')`)? If not, do nothing — Not-Desk
   isn't active.
2. If yes, check the window is eligible: `window.get_window_type() === Meta.WindowType.NORMAL`,
   `!window.get_transient_for()`, `!window.is_skip_taskbar()`. Dialogs/transient
   children/utility windows are left alone, same as today.
3. If eligible and not already on the Meta-0 monitor, `window.move_to_monitor(meta0Index)`.

**Delete entirely** (no longer needed under an unconditional policy):
`dockLaunchSource`, `PlacementRequests` (TTL/ambiguity/`consume`/`clear`), the
`captured-event`/`global.stage` click listener and its Ubuntu Dock UUID /
`ExtensionState` check, `Shell.WindowTracker` app-ID correlation, and the
`monitors-changed` handler (nothing cached to invalidate once there's no pending-request
state — topology is just re-read live each time).

**No Rust/host changes needed.** Confirmed: `gtk-launch` (`host/gnomadd/src/launch.rs`)
runs inside the same logged-in GNOME session the extension/Shell run in (same
`DISPLAY`/`WAYLAND_DISPLAY`/`DBUS_SESSION_BUS_ADDRESS`, same `graphical-session.target`),
so a companion-launched app's window fires the exact same `window-created`/`first-frame`
signals — it just needs to stop being excluded by the old click-correlation requirement.

**Tests (`scripts/tests/test_dock_placement.mjs`):** delete the click-correlation/TTL/
ambiguity test surface; replace with a small pure-function test (extract the eligibility +
decision check into one exported function placement.js can unit-test without GNOME
imports, matching the file's existing "no GNOME imports" convention) covering: no `Meta-0`
→ never moves; eligible normal window not yet on phone → moves; **already on phone → no-op
(`moves` stays empty — this idempotency matters because the live-test loop depends on a
Not-Desk reconnect never re-touching a window it already placed)**; transient/dialog
window → never moves; `is_skip_taskbar()` window → never moves. Reuse the existing
`fakeWindow()` helper.

**Known pre-existing CI gap, surfaced by validation, not introduced by this change:**
`test_dock_placement.mjs` is not run by any GitHub Actions workflow today — `contracts.yml`/
`host-linux.yml` run `pytest`/`swift test` but no `node --test` step exists anywhere.
Running it locally before the demo is still required verification, but consider adding a
`node --test` step to `host-linux.yml` (which already has the right path triggers) as a
fast follow-up so a future regression here doesn't ship silently. Not blocking.

**Docs:** update `docs/dock-relative-placement.md`'s "Scope / behavior" section to describe
the new unconditional policy and drop the Ubuntu-Dock-internals caveats that no longer
apply (no more dependency on `dashtodockContainer`/private `monitorIndex`). Name **two**
real behavior tradeoffs explicitly (validated as distinct, not one):
1. While Not-Desk is connected, there's no longer a way to launch a new window onto the
   *physical* monitor on purpose short of manually moving it back — intentional per Bud's
   request.
2. **New, separate risk:** the eligibility filter (NORMAL + non-transient + non-skip-taskbar)
   is not a safe proxy for "user-launched app window." A system-originated dialog that
   happens to satisfy all three checks — e.g. a polkit authentication/admin-password
   prompt — could get yanked onto the phone's virtual monitor away from whoever is at the
   physical keyboard. The old design excluded this by construction (nothing reached
   `placeWindow` without a prior recorded dock click); the new one does not. Flag as an
   accepted tradeoff, not a bug, but call it out so it isn't a surprise later.

**Implementation cleanup, not just logic removal:** dropping the click-correlation also
drops its diagnostics (`appId` via `Shell.WindowTracker` was the only identity the old
success log — `console.log(\`corrected ${appId}\`)` — had). Replace with something available
post-simplification, e.g. `window.get_wm_class()`, so a success/no-op is still observable
in the journal. `Clutter`, `GLib`, `Shell`, and `ExtensionState` imports in `extension.js`
all become unused once the click listener and TTL timestamps are gone — remove them as
part of the rewrite, don't leave dead imports.

**Verification:** `node --experimental-default-type=module --test scripts/tests/test_dock_placement.mjs`
passes. Live test after install (requires logout/login per the doc's existing note — no
safe live Shell reload): connect Not-Desk, launch an app from (a) the phone dock, (b) the
physical dock, (c) GNOMAD's iOS Home grid — all three should land on the phone monitor.
Confirm a window open *before* Not-Desk connects is never moved.

## Part B — Super+Shift+Right utility button

**No new infrastructure needed.** The Windows/Super key primitive already exists
(`RDPKeyboard.h`/`.mm`: `_win_pressed`/`toggleWinKey`, `RDPKeyboard.mm:221-224`,
`[self sendVirtualKey:(VK_LWIN | KBDEXT) up:_win_pressed]`) — symmetric with
`toggleCtrlKey`/`toggleAltKey`/`toggleShiftKey` — and is already included in `-reset`. It's
just never been wired to a button. The "hold modifiers, tap action key, release modifiers"
combo pattern this needs is the exact shape Ctrl+Alt+Delete already uses
(`GnomadFreeRDPDiagnosticSessionViewController.m:260-269`):
```
toggleCtrlKey; toggleAltKey; sendVirtualKeyCode:(VK_DELETE|KBDEXT); toggleAltKey; toggleCtrlKey;
```
Super+Shift+Right is the same shape: `toggleWinKey` → `toggleShiftKey` →
`sendVirtualKeyCode:(VK_RIGHT|KBDEXT)` → `toggleShiftKey` → `toggleWinKey`.

**Two source trees, kept byte-identical and test-enforced for `.m`/`.mm` files**
(`scripts/tests/test_track_c_bridge.py::test_native_bridge_mirrors_modified_sources`):
`apps/ios/GnomadLinuxApp/Sources/GnomadRDPBridge/` (the real shipping path, built via
`assemble-gnomad-app.sh` + xtool) and `apps/ios/Gnomad/RDP/Bridge/` (Xcode mirror). Every
`.m` edit below must land identically in both; headers aren't test-enforced but should stay
in sync by the same convention.

**Exact touch points:**
1. `apps/ios/GnomadCore/Sources/GnomadCore/RDP/RDPModels.swift:190-199` — add
   `case superShiftRight` to `RDPKeyboardShortcut` (next to `.ctrlAltDelete`).
2. `include/GnomadFreeRDPLauncher.h` (both trees) — add
   `GnomadRDPKeyboardShortcutSuperShiftRight` to the `GnomadRDPKeyboardShortcut` enum
   (`:22-30`).
3. `GnomadFreeRDPSessionLauncher.swift` (`GnomadLinuxApp/Sources/GnomadLinuxApp/`, and the
   `Gnomad/RDP/` mirror) — add one case to `objcShortcut(for:)`'s switch (`:94-104`).
4. `GnomadFreeRDPDiagnosticSessionViewController.m` (both trees):
   - `-gnomadSendShortcut:` (`:230-271`) — add the new case, built exactly like
     Ctrl+Alt+Delete's shape above using `toggleWinKey`/`toggleShiftKey`/
     `sendVirtualKeyCode:`.
   - `-gnomadInstallUtilityPad` (`:1035-1120`) — add one more full-width row below the
     existing Ctrl+Alt+Del row (same convention: spans `keysWidth`, bump
     `keysHeight`/`contentHeight`/`panelHeight` by one `buttonH + gap`), titled e.g.
     `"Super+Shift+→"`, built via the existing `-gnomadUtilityKeyButtonWithTitle:tag:action:`
     helper (`:1006-1012`) — same factory every other utility-pad button uses.
   - add a one-line `-gnomadUtilityPressSuperShiftRight:` action alongside the other
     one-shot press methods (`:1369-1407`), calling `-gnomadSendShortcut:` with the new case.
     This is a one-shot button like Ctrl+Alt+Del (presses and releases its own modifiers
     internally) — it does not need the held-modifier tint/toggle treatment the standalone
     Ctrl/Alt/Shift buttons get.
5. `GnomadApp.swift` wiring, `FreeRDPAdapter`, `ConnectionCoordinator` — **no changes**,
   already generic over any `RDPKeyboardShortcut` case.

**Caveat on the native Xcode tree, confirmed during validation:** `RDPKeyboard.h`/`.mm`
itself is not present anywhere under `apps/ios/Gnomad/RDP/Bridge/` in this checkout — the
native target must vendor it from somewhere outside this repo (no `.pbxproj` is checked in
either, consistent with this dev box having no Xcode at all). Since this plan only *calls*
the existing `toggleWinKey` method, not modifies `RDPKeyboard` itself, this isn't a blocker
for the Linux-cross/xtool path (the one actually shipped/installed to Bud's phone all
session) — but whoever next does a real Xcode build of the native target should spot-check
that its vendored `RDPKeyboard` also exposes `toggleWinKey` before assuming parity; it can't
be confirmed from this checkout.

**Platform scope:** deliberately shown on every session, Linux or Windows, matching the
existing Ctrl+Alt+Delete button's behavior today (the utility pad has zero
`hostPlatform` awareness anywhere in this layer — confirmed by grep). Super+Shift+Right/Left
is also a real Windows 10/11 "move window to monitor" shortcut, so this isn't actually
GNOME-only; Windows primary-mirror is currently gated off client-side regardless
(`windowsPrimaryMirror: false`), so the overlap is moot in practice. Platform-gating the
button would require new plumbing (threading `hostPlatform` down into the ObjC launcher,
which doesn't exist today) and isn't needed for this request.

**Tests:** extend `RDPClientContractTests.swift`'s existing shortcut-dispatch test(s)
(e.g. `fakeClientRecordsKeyboardShortcutsAndResizeRequests` or
`keyboardToggleAndShortcutsOnlyReachActiveSessionWhileConnected`) to cover
`.superShiftRight`, same pattern as the existing `.tab`/`.escape` cases — purely additive.
No existing test exercises `objcShortcut(for:)`'s exhaustiveness directly (caught only by
Swift's exhaustive-switch compile check); nothing new needed there beyond keeping the
switch exhaustive.

## Verification (both parts)

- `swift test` in `apps/ios/GnomadCore` — new shortcut-dispatch test passes, existing suite
  unaffected.
- `node --experimental-default-type=module --test scripts/tests/test_dock_placement.mjs` —
  simplified placement tests pass.
- `python3 -m pytest scripts/tests/test_track_c_bridge.py` — native/Linux-cross mirror check
  stays green (confirms both `.m` trees match byte-for-byte after the shortcut edit).
- `python3 scripts/validate_structure.py` — clean.
- Rebuild + reinstall via `scripts/linux-cross/assemble-gnomad-app.sh` + `xtool install` to
  Bud's iPhone (the only way to actually exercise UIKit/Shell-extension code — this dev box
  can't build or run either natively).
- Live, on-device: confirm the new button sends Super+Shift+Right and moves the focused
  window onto the phone monitor on demand.
- Live, host-side (requires logout/login on potna for the Shell-extension change — no safe
  live reload): connect Not-Desk, then confirm a window launched from (a) the phone dock,
  (b) the physical dock, and (c) GNOMAD's iOS Home grid all land on the phone monitor
  automatically; confirm a window already open *before* Not-Desk connects is never moved;
  reconnect Not-Desk once more and confirm the same already-placed window is never re-moved
  (idempotency).

## Scheduling and rollback

- **Do the host-side install-and-relogin cycle well before any demo recording window, not
  during it.** If anything behaves unexpectedly live (e.g. the polkit-dialog edge case
  above), fixing the *code* needs another full logout/login — there's no safe live Shell
  reload. Leave buffer time for a second cycle if needed.
- **Fast, live kill-switch if Part A misbehaves on camera, no logout required:**
  `gnomad dock-placement disable` (or `gnome-extensions disable gnomad-dock-placement@gnomad`)
  takes effect immediately and *stays* disabled (the marker-once logic in
  `host/gnomadd/src/dock_placement.rs` never re-enables a manual choice). This is the
  reason both parts of this request matter together: if the automatic correction ever does
  something wrong during recording, disable it live and fall back to Part B's manual
  Super+Shift+Right button — which has no dependency on the extension at all.

## Addendum (implementation time): generalized beyond this plan's literal text for universality

Two details above were written against Bud's specific host and were generalized during
implementation, per `docs/phone-display-window-placement-investigation.md`'s own earlier rule
("never hard-code index/rightward direction") — this plan's draft briefly violated that rule
for both:

- **Connector index, not just `Meta-0`.** Mutter assigns virtual-monitor connector names
  sequentially for the life of the GNOME session and never reuses one. `Meta-0` is only
  guaranteed right after a fresh login; a session that reconnects Phone Display a few times
  without logging out drifts to `Meta-1`, `Meta-2`, etc., and the literal string would then
  silently stop matching for any GNOMAD host, not just this one. `phoneMonitorIndex()` in
  `extension.js` instead scans `Meta-0` through `Meta-31` and uses whichever one currently
  resolves.
- **Both directions, not just Right.** `Super+Shift+Right` only reaches the phone monitor if
  it happens to be positioned to the right of the physical one in that host's own monitor
  arrangement — true on Bud's current `monitors.xml`, not guaranteed on any other GNOMAD
  host or after Bud's own layout changes. The utility pad ships both
  `GnomadRDPKeyboardShortcutSuperShiftLeft` and `...SuperShiftRight` as two half-width buttons
  on the same row, so whichever direction actually reaches the phone monitor on a given host,
  there's a working manual fallback. All touch points in Part B above (`RDPModels.swift`, both
  `GnomadFreeRDPLauncher.h` mirrors, both `GnomadFreeRDPSessionLauncher.swift` mirrors, both
  `GnomadFreeRDPDiagnosticSessionViewController.m` mirrors, `RDPClientContractTests.swift`) got
  the symmetric `superShiftLeft` case alongside `superShiftRight`.
