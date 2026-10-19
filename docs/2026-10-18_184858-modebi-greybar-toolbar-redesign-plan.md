# Modebi: safe-area-aware desktop viewport + collapsible floating toolbar

> **For Hermes:** Use subagent-driven-development skill to implement whichever track you're
> assigned, task-by-task. This is a plan only; no implementation, commit, or push has been
> performed.

## Context

Two related asks arrived together:

1. `docs/greybar-workaround.md`: the remote desktop should fill the full width of the phone
   screen, starting right below "the existing fixed gray overlay" and ending right above the
   home indicator, with the remote framebuffer resized to match that viewport's aspect ratio
   (not the full physical screen) so nothing is cropped, stretched, or just zoomed. The doc also
   asks to replace the fixed bottom controls toolbar with a single collapsible, draggable
   floating button.
2. Bud also wants the toolbar buttons redesigned using the `apple-design` skill, made
   collapsible to a single button, and dockable at the bottom home-indicator area — and wants
   to split the work between Claude and his Hermes/Codex agent running in parallel.

### What "the fixed gray overlay" and "the bottom controls toolbar" actually are

Grounded by reading the live code (not assumed from the doc's generic phrasing):

- **The gray overlay** is `_session_toolbar` — a plain `UIToolbar` (`barStyle="blackTranslucent"`,
  Keyboard/ExtKeyboard/Disconnect icon buttons) defined in the vendored
  `RDPSessionView.xib` (sibling `freerdp-ios-spike-linux` checkout, compiled into the app
  bundle as `RDPSessionView.nib`). It's positioned at the very top
  (`RDPSessionViewController.mm`'s `showSessionToolbar:`, `safe.top`, height
  `TOOLBAR_HEIGHT` = 44pt) and is **visible by default** — `sessionBitmapContextWillChange:`
  shows it unconditionally unless the user has explicitly set the `ui.hide_tool_bar` default,
  which nothing in this codebase ever does. Critically, `viewDidLayoutSubviews` currently sets
  `_session_scrollview`'s frame to the *full* `[[self view] bounds]`, so this toolbar **overlaps**
  the remote desktop rather than reserving space above it — the top ~44pt+safe-area of remote
  content is literally hidden behind it today. This is the "gray bar" the doc is reacting to.
- **The bottom controls toolbar** is `_modebiControlBar` in
  `ModebiFreeRDPDiagnosticSessionViewController.m` — the Keyboard/Keys/Mode/End four-button
  draggable bar added in `930289b`/`202ad33`. It already floats above the content without
  affecting the scrollview's frame, is already draggable, and already defaults to resting
  near the home indicator (`modebiDefaultControlBarCenter`/`modebiClampedControlBarCenter:`).
  What it lacks: a collapsed single-button state, Apple-grade materials/motion, and any real
  drag physics (today a release just leaves it wherever the finger let go — no velocity,
  no snapping).
- An earlier on-screen resolution label (`_modebiScalingLabel`, "Fixed WxH — scaled to fit, not
  resized", added in `8fed93c`) was removed in `930289b`'s overlay rewrite and no longer exists
  in current source — the matrix/handoff quotes referencing it are historical, not current UI.

### A non-obvious finding that changes where the real fix has to live

`RDPSession.mm`'s `-connect` only calls the delegate's `sizeForFitScreenForSession:` (the
native, live-viewport-aware sizing method) **when `FreeRDP_DesktopWidth`/`Height` is still 0**.
`RDPConnectionProfile`/`FreeRDPBookmarkDraft` (Swift, `ModebiCore`) always sets an explicit
non-zero `preferredWidth`/`preferredHeight` — defaulting to `RDPModels.swift`'s static
`portraitWidth = 1170` / `portraitHeight = 2298` for saved hosts with no explicit size. So for
every normal saved-profile connection, the **native fit-to-viewport sizing never runs at all**;
the actual negotiated resolution comes entirely from that Swift-side static constant. Fixing
"resize the framebuffer to match the viewer's aspect ratio" therefore requires a **Swift-side**
change to how that default is computed, not just a native UIKit layout fix — the native fix
alone would only affect the ad-hoc/no-saved-size fallback path and the separate phone-display-mode
live-resize path (`modebiRequestPhoneDisplaySize:`), not normal saved-desktop connects.

Also worth knowing before editing: `scripts/tests/test_track_c_bridge.py` already (a) requires
`RDPSessionViewController.mm` and `apps/ios/Modebi/RDP/Bridge/RDPSessionViewController.mm` (and
the same pair for `ModebiFreeRDPDiagnosticSessionViewController.m`, `ios_freerdp_ui.mm`,
`ModebiFreeRDPLauncher.m`) to be **byte-identical**, and (b) already asserts
`RDPSessionViewController.mm` contains neither the literal `1170` nor `2532` — i.e. the
"don't hardcode it" direction in the doc's own "one adjustment I'd make" is already the
enforced convention here, just not yet applied to `RDPModels.swift`'s Swift-side default.

## Parallelization plan for two agents

Genuinely zero file overlap between the two tracks — this is a clean split:

- **Track A** (viewport/safe-area + resolution-matches-viewport): `RDPSessionViewController.mm`/
  `.h` (both mirrors), `RDPModels.swift`, possibly `FreeRDPAdapter.swift`/
  `ModebiFreeRDPLauncher.m` if the live screen metrics need threading through at present-time.
- **Track B** (collapsible single-button floating toolbar, Apple-design motion/materials, dock
  snapping): `ModebiFreeRDPDiagnosticSessionViewController.m`/`.h` (both mirrors). Optional
  stretch, same track: the SwiftUI pre-connect cluster (`DesktopToolbar.swift`,
  `DesktopView.swift`'s `controlCluster`, `KeyboardToolbar.swift`) for visual consistency,
  since that cluster is only actually seen before the native full-screen controller takes over.

Both tracks touch the shared mirror-consistency test
(`python3 -m pytest scripts/tests/test_track_c_bridge.py`) and `docs/host-compatibility-matrix.md`,
but at the *end* of each track (a new dated entry each), not mid-work — no real collision.

## Track A — safe-area-aware viewport, resolution matches viewer

**Files:** `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/{RDPSessionViewController.mm,include/RDPSessionViewController.h}`,
mirrored into `apps/ios/Modebi/RDP/Bridge/`; `apps/ios/ModebiCore/Sources/ModebiCore/RDP/RDPModels.swift`;
`docs/host-compatibility-matrix.md`.

1. Add a layout-metrics helper on `RDPSessionViewController` that computes the viewer frame as:
   `y = safe.top + (toolbar visible ? TOOLBAR_HEIGHT : 0)`, `height = bounds.height - y - safe.bottom`,
   `x = safe.left`, `width = bounds.width - safe.left - safe.right` — the doc's own formula,
   expressed against this codebase's real variables.
2. Change `viewDidLayoutSubviews`'s `[_session_scrollview setFrame:...]` to use this frame
   instead of the full `[[self view] bounds]`, so the top toolbar reserves space instead of
   overlapping remote content (doc items 1, 2, 4).
3. `showSessionToolbar:` currently only moves `_session_toolbar`'s own frame on show/hide;
   add a `setNeedsLayout` there so toggling it live resizes the viewport immediately too.
4. Update `sizeForFitScreenForSession:` and `modebiPhonePixelsForViewSize:` to measure from
   this new viewer frame instead of the full view bounds — fixes the ad-hoc/no-saved-size
   fallback path and the phone-display-mode live-resize path (doc items 3, 10).
5. **The actual fix for normal saved-profile connects**, per the finding above: in
   `RDPModels.swift`, replace the static `portraitWidth`/`portraitHeight` with a value computed
   before the native controller is ever presented, from `UIScreen.main.bounds`,
   `UIScreen.main.nativeScale`, the active window scene's `keyWindow?.safeAreaInsets`, and a
   `TOOLBAR_HEIGHT` Swift constant kept next to a comment pointing at the native `#define` so
   the two can't silently drift. Apply the doc's exact formula, convert to pixels, round to even
   dimensions (matching `modebiPhonePixelsForViewSize:`'s existing convention).
6. Confirm (or extend) the existing debounced `viewWillTransitionToSize:` /
   `modebiSendPendingMonitorLayout` rotation path covers sessions using the new dynamic default,
   per doc item 9.
7. Update `scripts/tests/test_track_c_bridge.py`'s needles for any new/renamed identifiers.
8. Mirror every change byte-for-byte into `apps/ios/Modebi/RDP/Bridge/`.

**Verification:** `python3 -m pytest scripts/tests`; `scripts/linux-cross/assemble-modebi-app.sh`;
standalone `swift build --build-system swiftbuild --triple arm64-apple-ios` for `ModebiCore`/
`ModebiUI`. **Device-required, per this repo's own stop-gate convention:** install via
`xtool install`, connect a saved desktop, screenshot-confirm the remote desktop begins directly
under the gray bar with nothing hidden behind it and ends right at the home indicator with no
letterboxing, then rotate and confirm it recalculates. Record as a new dated entry in
`docs/host-compatibility-matrix.md` — do not claim done from a clean build alone.

## Track B — collapsible single-button floating toolbar

**Files:** `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/{ModebiFreeRDPDiagnosticSessionViewController.m,include/ModebiFreeRDPDiagnosticSessionViewController.h}`,
mirrored into `apps/ios/Modebi/RDP/Bridge/`; `docs/host-compatibility-matrix.md`. **In scope,
same track** (confirmed with Bud): `apps/ios/ModebiUI/Sources/ModebiUI/Features/Desktop/{DesktopToolbar.swift,DesktopView.swift,KeyboardToolbar.swift}`
get the same collapsible/material/motion treatment for visual consistency with the native bar,
even though that SwiftUI cluster is only visible briefly before the native controller takes
over a connected session.

**Default state (confirmed with Bud): start expanded, remember the user's last collapsed/expanded
choice.** Persist via `NSUserDefaults` (native side) and the existing `UserDefaults`-backed
settings convention this codebase already uses elsewhere (SwiftUI side) — not a one-time
auto-expand-then-collapse; the bar simply opens in whatever state it was left in last time,
defaulting to expanded on first install.

Apple-design principles this applies (from the skill, not restated in full):

1. **Materials over flat color.** Replace the flat `blackColor` 72%-alpha buttons with a
   `UIVisualEffectView`/`UIBlurEffect(style: .systemThinMaterialDark)` container, matching
   `DesktopToolbar`'s existing SwiftUI `.thinMaterial` Capsule treatment so the two layers feel
   like one design language.
2. **Collapsed state.** A single ~44x44pt circular glyph button (SF Symbol) replaces the
   Keyboard/Keys/Mode/End row when collapsed. Tapping it expands to the full row; a small
   affordance on the expanded bar collapses it back.
3. **Interruptible, critically-damped expand/collapse.** Animate via `UIViewPropertyAnimator`
   with `UISpringTimingParameters(dampingRatio: 1.0)` (no overshoot — this is chrome revealing,
   not a flick) for the container bounds/corner-radius morph, cross-fading the button row.
   Respect `UIAccessibility.isReduceMotionEnabled` with a plain opacity cross-fade fallback.
4. **Haptic on the same frame as the visual commit** — one light `UIImpactFeedbackGenerator`
   tick exactly when collapse/expand lands, not before or after.
5. **Real drag physics.** Track pan-gesture velocity (`velocityInView:`, not just
   `translationInView:`), and on release, project the landing point
   (`projected = position + (velocity/1000)·0.998/(1−0.998)`), snap to the nearest horizontal
   edge at a vertical position still clamped to hover just above the home indicator (reusing
   `modebiClampedControlBarCenter:`), animating with a spring seeded with the release velocity.
   Replaces today's "stays wherever you let go" with an actual dock-to-the-home-indicator flick,
   directly answering "able to be moved to the bottom's home indicator area."
6. Keep the utility pad / mode action-sheet reachable only once expanded; collapsing while the
   utility pad is open should close it first (same mutual-exclusion the Keyboard/Keys buttons
   already have).
7. Persist collapsed/expanded state across sessions (`NSUserDefaults`, new key e.g.
   `ui.control_bar_collapsed`); read it on `viewDidLoad` to set initial state, defaulting to
   expanded when absent (first install).
8. Apply the same collapsible-single-button + material + spring-motion + persisted-state
   treatment to the SwiftUI `controlCluster` (`DesktopView.swift`'s drag handle +
   `KeyboardToolbar`/`DesktopToolbar`), using `@AppStorage` for the persisted boolean so both
   layers read/write compatible semantics even though they're different UI stacks and don't
   need to share the literal same default key.
9. Mirror byte-for-byte into `apps/ios/Modebi/RDP/Bridge/`; update
   `scripts/tests/test_track_c_bridge.py` needles for new identifiers.

**Verification:** `python3 -m pytest scripts/tests`; Linux-cross build; **device-required**:
confirm collapse/expand live, confirm a flick docks the single button near the home indicator
on either side, confirm dragging still clamps correctly above the system keyboard when it's
showing. Record as a new dated entry in `docs/host-compatibility-matrix.md`.

## Decisions (confirmed with Bud)

1. Default state: start expanded each session, remember the user's last collapsed/expanded
   choice via persisted state on both layers (not a one-time auto-expand-then-collapse).
2. Scope: both layers — the native live-session bar (primary) and the SwiftUI pre-connect
   cluster (`DesktopToolbar`/`KeyboardToolbar`/`DesktopView`'s drag handle), both folded into
   Track B.
3. Track assignment: **Claude takes Track A** (viewport/safe-area + Swift-side resolution
   math — cross-language reasoning across the non-obvious call path described above).
   **Hermes takes Track B** (toolbar collapse/materials/motion/drag-physics — self-contained
   UIKit + SwiftUI work, now across both the native bridge files and `ModebiUI`'s Desktop
   feature).
