# Modebi native direct-touch implementation plan

## Goal

Implement `docs/direct-touch.md` on top of Modebi's existing FreeRDP iOS
client so a finger manipulates the Ubuntu desktop at the point touched. Native
RDP touch (MS-RDPEI) is the preferred transport; an explicitly labeled
absolute-mouse fallback remains available when native touch is not negotiated.

This document is a plan only. It does not authorize host display changes, add a
second input transport, or claim that direct touch is already complete.

## Findings from the current repository

The feature is not starting from zero:

- The shipping Linux-cross app embeds FreeRDP `3.32.2-dev0` at commit
  `d66f15c33` and already enables `FreeRDP_MultiTouchInput`.
- `ios_freerdp.mm` captures the negotiated `RdpeiClientContext`, and touch
  events already use the same ordered main-thread-to-FreeRDP event pipe as
  mouse, keyboard, and display-resize input.
- `RDPSessionView.mm` enables UIKit multi-touch and forwards two simultaneous
  direct contacts over RDPEI.
- Real iPhone testing on 2026-10-17 proved that GRD/Mutter converts those RDPEI
  contacts into real Wayland touch on both the mirrored session at port 3390
  and the independent `modebi-phone` session at port 3389. The evidence is in
  `HANDOFF.md` and `docs/host-compatibility-matrix.md`.

The current behavior is nevertheless not the requested feature:

- A lone finger is deliberately withheld from RDPEI. Its pan moves a mouse
  cursor relatively, so today's default interaction is still trackpad-like.
- Native forwarding begins only when a second finger arrives and is capped at
  two contacts.
- Contact IDs are array indexes. Removing the first contact can renumber the
  remaining contact, so IDs are not stable for the full gesture lifetime.
- `touchesCancelled` is transmitted as a normal touch end even though the
  bundled FreeRDP API exposes `TouchCancel`.
- RDPEI availability and send failures are not surfaced to the UI. A user
  cannot tell native touch from emulated mouse input.
- `ModebiUI` has a `Direct`/`Trackpad` picker, but it changes only SwiftUI
  placeholder state. The live RDP session is a full-screen native controller,
  so the picker does not change native input behavior while connected.
- The remote cursor is always managed by the server callbacks rather than by
  the selected input mode.
- The iOS keyboard works through the existing explicit Keyboard control, but
  the client has no remote semantic-focus signal that can identify an editable
  Ubuntu control. Automatically opening the keyboard after every tap would be
  incorrect.
- Wayland + GNOME Remote Desktop is proven. X11 + xrdp and other RDP servers
  remain untested and must not be advertised as native-touch capable.

## Product and architecture decisions

1. **Direct Touch is the default.** Every direct `UITouch` is sent immediately
   as a native RDPEI contact when the channel is negotiated. Tap, double tap,
   long press, swipe, drag, pinch, and multifinger interpretation belong to the
   remote desktop/application; Modebi does not synthesize client-side gesture
   substitutes on the native path.
2. **Mouse Compatibility is a separate mode.** It keeps the existing relative
   one-finger pointer movement, click/right-click/drag behavior, mouse wheel,
   and connected mouse/trackpad support. Rename the UI concept from `Trackpad`
   to `Mouse Compatibility` so the label matches the feature contract.
3. **Fallback is explicit.** If Direct Touch is selected but RDPEI is absent,
   direct finger input uses absolute-position mouse events. The live controls
   must say `Mouse fallback`; pinch and other unsupported multi-touch behavior
   must not be presented as available.
4. **Transport capability comes from the RDP session.** `modebid` cannot know
   what a particular RDP server negotiated. The native bridge reports RDPEI
   channel state, protocol version, and failures to `FreeRDPAdapter`; do not add
   a misleading static `nativeTouch` field to `/v1/capabilities`.
5. **No new host injector for the proven Wayland path.** GRD/Mutter already
   performs the Ubuntu-side injection. A custom Wayland helper, `/dev/uinput`
   service, or privileged daemon would duplicate the RDP server, expand the
   security boundary, and is out of scope unless a future server-specific
   investigation demonstrates a concrete need.
6. **Do not guess remote text focus.** For this implementation, a direct tap
   focuses the remote field and the user explicitly opens the native iOS
   keyboard with the existing Keyboard control. This satisfies text editing
   without opening the keyboard for every icon, button, or desktop tap. If
   automatic presentation is later required, it needs a separately reviewed
   authenticated AT-SPI/focus signal from the host companion; coordinates
   alone are not sufficient.
7. **The live mode control belongs in the native session overlay.** The native
   RDP controller covers the SwiftUI Desktop tab while connected. Swift state
   still supplies/persists the default and receives status updates, but the
   connected-session selector must be reachable from
   `ModebiFreeRDPDiagnosticSessionViewController`.

## Target state by layer

### 1. iOS touch capture

`RDPSessionView` owns direct-finger capture and a small contact tracker:

- Accept only `UITouchTypeDirect`; indirect pointer input stays on the mouse
  path.
- Assign a stable external contact ID on touch begin and retain it until end or
  cancel. Use an ID map/free-list rather than the mutable array index.
- Support the maximum useful UIKit contact count up to the negotiated/client
  limit instead of hard-capping at two. Start with ten contacts if FreeRDP does
  not expose a smaller negotiated limit.
- Send begin, update, end, and cancel as distinct phases. Switching modes,
  resizing the bitmap, disconnecting, or background suspension cancels all
  active contacts before resetting the tracker.
- Use event locations in the actual remote content view. Ignore touches in
  letterbox/control-overlay regions, clamp to `0...(width-1)` and
  `0...(height-1)`, and derive the mapping from the live remote bounds after
  zoom, rotation, or DISP resize. Keep the mapper isolated and deterministic so
  it can be tested without a live RDP server.
- Forward motion continuously and in order. Coalesced UIKit samples may be
  used only after measuring that they improve smoothness without flooding the
  event pipe; correctness does not depend on them.

In Direct Touch/native mode, disable the one-finger tap, long-press, mouse-pan,
local scroll-view pan, and local pinch recognizers that would duplicate or
cancel the raw contact stream. Do not reserve two- or three-finger gestures for
local viewport control. The remote side receives all direct contacts.

### 2. Input transport

Extend the existing event-pipe contract rather than calling FreeRDP from the
UIKit thread:

- Replace integer phase magic with named begin/update/end/cancel values shared
  by `RDPSessionView.mm`, `ios_freerdp_events.mm`, and `ios_freerdp.mm`.
- Route cancel to `RdpeiClientContext.TouchCancel` (or the equivalent raw event
  with `RDPINPUT_CONTACT_FLAG_CANCELED` if required by the pinned API).
- On RDPEI channel connect, read `GetVersion`/`GetFeatures` where available and
  publish a native-touch capability snapshot. Clear it on channel disconnect.
- Preserve the event pipe's FIFO ordering. Do not switch a gesture from RDPEI
  to mouse after it has begun. If a native send fails, cancel/reset the gesture,
  report the failure, and use fallback only for the next gesture.
- Add focused logging for capability transitions and failed contact sends. Do
  not restore unconditional per-move logging in production.

The bridge must expose these session states to Swift:

- `negotiating`
- `nativeRDPEI(version, features)`
- `absoluteMouseFallback(reason)`
- `unavailable(reason)` when neither path can safely accept input

### 3. Ubuntu input injection

For the supported target, Ubuntu injection remains:

`UITouch -> ordered Modebi event pipe -> FreeRDP RDPEI -> GNOME Remote Desktop -> Mutter/Wayland touch`

Record this as supported only for combinations actually tested. For X11/xrdp
or another server:

- If RDPEI negotiates and a touch-aware application proves real touch, add a
  matrix entry for that exact combination.
- If RDPEI is absent, stay in labeled absolute-mouse fallback.
- Do not add `xdotool`, hardcoded wheel events, keyboard zoom shortcuts, or a
  privileged injection daemon as a silent substitute for native touch.

## Implementation phases

### Phase 1 — Input model, capability plumbing, and cleanup rules

**Primary files**

- `apps/ios/ModebiCore/Sources/ModebiCore/RDP/RDPClient.swift`
- `apps/ios/ModebiCore/Sources/ModebiCore/RDP/RDPModels.swift`
- `apps/ios/ModebiCore/Sources/ModebiCore/RDP/FreeRDPAdapter.swift`
- `apps/ios/ModebiCore/Sources/ModebiCore/RDP/FakeRDPClient.swift`
- `apps/ios/ModebiLinuxApp/Sources/ModebiLinuxApp/ModebiApp.swift`
- `apps/ios/ModebiLinuxApp/Sources/ModebiLinuxApp/ModebiFreeRDPSessionLauncher.swift`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/include/ModebiFreeRDPLauncher.h`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/ModebiFreeRDPLauncher.m`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/include/ModebiFreeRDPDiagnosticSessionViewController.h`

Add a core `RDPInputMode` (`directTouch`, `mouseCompatibility`) and negotiated
input-support model. Extend `RDPClient` with an active-session mode setter and
observable input status. Pass the preferred mode into a new session, allow the
native overlay to change it while connected, and propagate native capability
changes back to Swift on the main actor. The fake client records mode changes
and can simulate native/fallback status.

Define one cleanup contract now: mode changes, bitmap changes, backgrounding,
and disconnect must release mouse buttons, cancel native contacts, reset held
modifiers where appropriate, and leave no gesture active in the next mode.

**Gate:** core tests demonstrate default Direct Touch, active-session mode
forwarding, capability transitions, stale-session generation protection, and
cleanup on disconnect before raw touch behavior changes.

### Phase 2 — Correct native contact engine

**Primary files**

- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/include/RDPSessionView.h`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/RDPSessionView.mm`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/include/ios_freerdp.h`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/ios_freerdp.mm`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/ios_freerdp_events.mm`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/RDPSessionViewController.mm`

Replace `_pendingSingleTouch`/`_multiTouchContacts` with the stable contact
tracker. In Direct Touch/native mode, send the first finger immediately, lift
the two-contact cap, implement true cancellation, and disable every competing
direct-touch recognizer. Keep indirect pointer recognizers active.

Before `sessionBitmapContextWillChange`, on orientation/DISP resize, and on
session teardown, cancel all active contacts. Recalculate mapping only after
the new remote bitmap dimensions and view bounds are installed.

Where the same bridge file exists under `apps/ios/Modebi/RDP/Bridge/`, mirror it
and extend `scripts/tests/test_track_c_bridge.py` so future changes cannot drift.
Files that only exist in the Linux-cross target remain there; native-Xcode
support is not claimed until its externally supplied FreeRDP sources are
patched and device-tested.

**Gate:** an iOS build succeeds, stable IDs survive arbitrary begin/end order,
cancel is distinct from end, one finger produces RDPEI without a mouse event,
and a five-contact synthetic sequence preserves every identifier.

### Phase 3 — Absolute fallback, Mouse Compatibility, cursor, and live UX

**Primary files**

- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/RDPSessionViewController.mm`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/ModebiFreeRDPDiagnosticSessionViewController.m`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/RDPSessionView.mm`
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Desktop/InputMode.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Desktop/DesktopToolbar.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Desktop/VirtualTrackpadView.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/App/ModebiAppState.swift`

Add a reachable native mode control to the existing movable
Keyboard/Keys/End overlay, preferably a compact menu rather than making the
bar wider than the phone. Its title/status distinguishes:

- `Direct Touch` — RDPEI active
- `Direct Touch · Mouse fallback` — absolute mouse emulation active
- `Mouse Compatibility`

Direct Touch fallback maps one finger to the exact remote coordinate. Tap sends
an absolute move plus click; press/move/release holds the primary button for
dragging; long press may send a right click. Additional fingers are ignored
with the UI already declaring that native multi-touch is unavailable. Do not
map pinch to keyboard shortcuts or pretend it succeeded.

Mouse Compatibility retains relative pointer movement and explicit mouse
semantics. Add a conventional two-finger wheel-scroll recognizer if the
existing behavior does not provide reliable scrolling. Physical mouse/trackpad
hover, primary/secondary click, and wheel input remain mouse events.

Hide the server cursor while Direct Touch is selected, including after later
server cursor-shape callbacks. Show it in Mouse Compatibility. Add a debug-only
or Settings-level `Show remote cursor in Direct Touch` override; never draw an
artificial finger marker.

Wire or remove the current visual-only Swift `VirtualTrackpadView`. It must not
remain as a control that says input is unsent. Persist the last selected mode,
but default fresh installs and profiles to Direct Touch.

**Gate:** switching modes during a live session changes actual native behavior,
never leaves a pressed button/contact behind, and the displayed native/fallback
status matches the negotiated channel.

### Phase 4 — Keyboard and viewport integration

Keep the existing explicit Keyboard button as the presentation trigger. Audit
the current dummy-text-field/RDPKeyboard path for:

- text insertion, including composed Unicode where FreeRDP supports it
- backspace and forward delete
- Enter, Tab, Escape, arrows, Ctrl/Alt/Shift, and common shortcuts
- reliable dismissal from the same Keyboard button and system keyboard
- hardware keyboard coexistence

When the keyboard changes frame, size/position the visible RDP viewport and
floating controls using the actual keyboard intersection and safe-area insets.
Do not change remote touch coordinates because the keyboard covered part of the
screen; mapping remains against the transformed remote content view. Preserve
the current remote zoom/offset as far as possible and keep the touched/focused
area visible when the user has manually positioned it.

Do not auto-open the keyboard on every direct tap. If automatic editable-focus
detection becomes a hard acceptance requirement, stop and scope a separate
host companion extension using AT-SPI focus events, including authorization,
privacy, reconnect, per-user-session routing, and GDM limitations.

**Gate:** a user can tap a remote text field, explicitly open the iOS keyboard,
type/edit/use modifiers, dismiss it, and continue tapping accurately in both
orientations.

### Phase 5 — Automated and real-device verification

Add tests at the layer where they can provide real signal:

- **ModebiCore tests:** input-mode defaults/persistence, adapter forwarding,
  capability transitions, fallback reasons, and stale callback suppression.
- **Contact tracker/mapper tests:** stable IDs, out-of-order lifts, cancel-all,
  ignored indirect touches, multi-contact limit, edges/corners, letterbox
  rejection, zoom/offset mapping, portrait/landscape, and post-resize mapping.
  Keep the math/state helper independent of UIKit where practical so it can run
  in the existing Linux test workflow; add an iOS XCTest for UIKit lifecycle
  integration.
- **Bridge guard tests:** named phase values, `TouchCancel`, RDPEI capability
  callbacks, mirror parity, and no simultaneous RDPEI+mouse path for one direct
  gesture.
- **Build checks:** `swift test` for `ModebiCore`, `python3
  scripts/validate_structure.py`, `python3 -m pytest scripts/tests`, and the
  real iOS SDK/Linux-cross assembly.

Then install on the physical iPhone and run the following matrix against both
known Wayland targets (3389 independent portrait and 3390 mirrored), recording
the exact build, device, server/session, and evidence in
`docs/host-compatibility-matrix.md`:

1. Tap launcher icon and buttons at all four content corners with no visible
   cursor movement.
2. Double-tap a target that has observable double-click behavior.
3. Long-press a target with a context menu.
4. Swipe a touch-aware browser/list and verify native kinetic scrolling.
5. Drag a window by its title bar and drop a draggable object.
6. Pinch in a known touch-aware application and capture two stable contact IDs
   plus visible zoom behavior.
7. Exercise at least three simultaneous fingers and verify no ID reassignment.
8. Focus and edit a text field with the native keyboard, shortcuts, and
   dismissal.
9. Rotate portrait to landscape and back; repeat corner taps after each DISP or
   scale-to-fit change.
10. Switch live between Direct Touch and Mouse Compatibility and verify cursor,
    drag, click, and scroll behavior in each.
11. Force RDPEI off in a development build/server configuration and verify the
    UI says `Mouse fallback`, taps remain absolute, and pinch is not claimed.
12. Repeat representative gestures over the normal LAN/VPN path and note
    responsiveness; capture event timestamps only if lag or reordering is
    observed.

No acceptance claim is made from `CHANNEL_RC_OK` alone. Each native gesture
needs an observable remote application result, and unsupported combinations
must remain labeled fallback/unsupported.

## Acceptance mapping

| Spec criterion | Required evidence |
| --- | --- |
| Tap launches/activates without moving a cursor | Direct mode, native RDPEI status, cursor hidden, launcher/button result visible |
| Natural swipe scrolling | Touch-aware remote app reacts to one-finger RDPEI movement; no wheel synthesis on native path |
| Drag without virtual mouse | Continuous one-finger down/move/up moves a window/object |
| Pinch/multifinger gestures | Two or more stable contacts plus visible compatible-app response |
| Native keyboard editing | Remote field focus, explicit keyboard open, insertion/deletion/modifiers/dismissal |
| Correct coordinates after resize/rotation | Edge/corner suite before and after each geometry change |
| Selectable input modes | Live native control changes actual behavior and cursor policy |
| Responsive transport | Ordered event stream with no stuck contacts; real-network observation recorded |
| Honest unsupported behavior | Negotiated capability shown; forced-no-RDPEI test visibly uses labeled fallback |

## Stop gates and known limits

- If RDPEI is not negotiated, do not spend time on gesture recognizers hoping
  to recreate native multitouch. Ship the labeled absolute-mouse fallback for
  that server and record the compatibility result.
- If a FreeRDP touch call fails mid-gesture, reset cleanly and diagnose before
  adding retries. Replaying or changing transport mid-gesture can leave the
  remote session with a stuck contact.
- Do not claim X11 support from the Wayland result. Add X11/xrdp only after its
  own channel and application evidence exists.
- The current native-Xcode tree does not compile the Linux-cross touch bridge.
  Treat that as a separate distribution-path gate, not as proof that the
  feature works there.
- Automatic remote editable-focus detection is not available in standard RDP
  input callbacks used here. Keep keyboard presentation explicit unless the
  companion focus extension is separately approved.
- Existing clipboard and background/foreground reconnect bugs are independent
  work and must not be folded into this feature.

## Recommended commit sequence

1. `feat(rdp): model input modes and negotiated touch capability`
2. `feat(rdp): send stable one-to-many direct contacts over RDPEI`
3. `feat(rdp): add absolute fallback and live input-mode controls`
4. `feat(rdp): apply direct-touch cursor and keyboard viewport policy`
5. `test(docs): verify direct touch on device and record compatibility`

The feature is complete only after all ten criteria in `docs/direct-touch.md`
have corresponding passing device evidence, with the exact native or fallback
transport named for each tested host/session combination.
