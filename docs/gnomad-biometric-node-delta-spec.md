# GNOMAD privacy, window-state, website, and Node refresh

Status: implementation-ready delta specification  
Repository: `~/modebi`  
Baseline: current `main`, including the Ubuntu/GNOME window refresh in commit `a42d573`  
Relationship to earlier specs: this document overrides only the behaviors named below. Preserve `docs/gnomad-redesign-spec.md` and `docs/gnomad-ubuntu-window-delta-spec.md` everywhere else.

## Paste-ready prompt for the coding agent

Implement this specification in the existing GNOMAD iOS codebase. Begin by reading the two earlier GNOMAD redesign specs and inspecting the current SwiftUI and native Objective-C implementation. This is an incremental security and interaction pass, not a rewrite.

Preserve all working RDP, session lifecycle, direct-touch, machine storage, pairing, host-app launch, Terminal, Files, display adaptation, GNOMAD window styling, safe-area handling, keyboard handling, and accessibility behavior unless this specification explicitly changes it.

Use real state and real actions. Do not ship decorative controls, simulated biometric success, fake permissions, hard-coded machine data, or dead links. Add deterministic unit tests around the security decisions and Node layout calculations. Add previews or test fixtures for the states listed under “Required review states.” Run every available validation/build/test command and report device-only gaps.

## 1. Machines windows: separate expand and minimize controls

The current implementation assigns one orange Minimize button to a compact ↔ expanded toggle. Replace that behavior with state-specific controls that follow desktop-window semantics.

Both **Your Machines** and **On Ubuntu Desktop** have exactly two reveal states:

- `compact`: the existing useful compact preview remains visible. This is not title-bar-only.
- `expanded`: the complete existing section content is visible.

### Compact state

- Minimize control: inert gray.
- Full Screen / maximize-square control: active tangerine.
- Close control: inert gray.
- Tapping Full Screen changes only that window to `expanded`.
- Accessibility label: `Expand Your Machines` or `Expand On Ubuntu Desktop`.

### Expanded state

- Minimize control: active tangerine.
- Full Screen control: inert gray.
- Close control: inert gray.
- Tapping Minimize changes only that window to `compact`.
- Accessibility label: `Minimize Your Machines` or `Minimize On Ubuntu Desktop`.

### Transition rules

- Keep `compact` as the default first-appearance state.
- Use the existing `GnomadMotion` timing and Reduce Motion fallback.
- Only the outgoing active control fades to gray while the incoming control becomes tangerine; do not make both active simultaneously.
- Do not use Full Screen to cover the whole device or hide the other Machines section. Here it means “fully expand this section window.”
- Do not regress the compact previews, CTA placement, app search, machine actions, or root scrolling behavior.

Update previews to demonstrate both states for both windows.

## 2. Protect machine network addresses

Raw saved network endpoints must no longer be casually visible on machine cards.

### Default presentation

- Replace the current visible `profile.host:profile.rdpPort` with a fixed-length masked value such as `••••••••:3389`.
- Mask IPv4, IPv6, Tailscale addresses, DNS hostnames, and any future endpoint representation consistently. A fixed-length mask is preferred because it leaks less than preserving the original character count or IP structure.
- It is acceptable to leave the port visible; never expose the host portion by default.
- The masked text must be the value exposed to VoiceOver. Accessibility must not read the hidden raw host.
- Do not change the actual saved `HostProfile`, connection target, reachability probe, pairing address, or RDP behavior. This is presentation-layer redaction only.

### Reveal control

- Place an eye/eye-slash button next to the masked endpoint.
- Visible icon target: visually compact; interactive target at least 44 × 44 pt.
- Accessibility label when hidden: `Reveal network address for <machine name>`.
- Accessibility label when revealed: `Hide network address for <machine name>`.
- Tapping Reveal must authenticate before showing the raw endpoint.
- Tapping Hide conceals it immediately without authentication.
- Reveal state is scoped to the individual machine card.
- Automatically conceal all revealed endpoints after 15 seconds, when the Machines tab disappears, whenever the scene becomes inactive/backgrounded, and whenever the app privacy shield appears.
- Do not persist reveal state.
- Do not put raw endpoints into confirmation dialogs, analytics, debug UI, preview fixtures, screenshots, or accessibility values while hidden.

Create a small formatter/presentation helper rather than duplicating redaction logic. Add tests for IPv4, IPv6, hostname, custom port, empty/malformed values, and accessibility text.

## 3. Face ID / biometric authentication architecture

Use Apple’s `LocalAuthentication` framework through one injectable service, not direct `LAContext` calls scattered across views.

Suggested logical components (adapt names to the project):

```text
App/Security/
  GnomadAuthenticator.swift
  GnomadPrivacyController.swift
  PrivacyShieldView.swift
```

The authenticator must have a protocol/mock so unit tests and SwiftUI previews never display a real system authentication prompt.

### Authentication policy

- Present Face ID first on Face ID devices.
- Use `LAPolicy.deviceOwnerAuthentication` so the system can offer device-passcode fallback instead of permanently locking a legitimate user out after biometric failure or lockout.
- Adapt visible wording to the available biometry type: Face ID, Touch ID, or device authentication.
- Create a fresh `LAContext` for a new authentication attempt; do not retain one indefinitely.
- Never treat an error, cancellation, background interruption, or unavailable policy as success.
- Serialize attempts so rapid taps cannot create stacked system prompts.
- A successful authentication may satisfy other sensitive actions for a short 60-second grace window. Invalidate that authorization immediately on backgrounding or explicit app lock.
- Authentication reasons must be specific:
  - App unlock: `Unlock GNOMAD.`
  - Endpoint reveal: `View this machine’s network address.`
  - Machine details: `View or edit this machine’s connection details.`
  - Security-setting change: `Change GNOMAD’s app-lock setting.`

### Face ID usage description

Add `NSFaceIDUsageDescription` to every shipped app target/plist path, including the Xcode target and Linux-cross/xtool packaging path. Suggested copy:

`Use Face ID to unlock GNOMAD and protect saved machine details.`

Verify the key is present in the final built application, not merely in one source plist.

### App access lock

Add an opaque GNOMAD privacy shield above all dashboard and live-session content while locked.

- If app lock is enabled, require authentication on cold launch before app content is visible.
- Require authentication whenever the app returns from background.
- A transient `.inactive` state caused by a system sheet or authentication prompt may show the privacy shield but must not recursively trigger another prompt.
- Show the privacy shield immediately whenever the scene is not active so the app switcher cannot capture machine data or the live remote desktop.
- The shield may use the GNOMAD mark, `GNOMAD is locked`, and an `Unlock` button. Do not show machine names, addresses, session content, or screenshots behind translucent material.
- Authentication cancellation/failure leaves the shield in place and offers Retry. Do not disconnect a live RDP session solely because the UI is locked.
- Preserve the existing background disconnect assertion/session lifecycle. The privacy controller must not create a second competing scene-phase handler that changes transport behavior.
- Do not allow taps to pass through the shield.

### Machine details gate

- Authenticate before presenting any view/edit machine-details UI for an existing profile.
- This applies to the ellipsis/settings button, whole-card details action for offline machines, accessibility `Details`/`Settings` actions, and any Settings-tab saved-machine management route.
- Only assign/present `editingProfile` after authentication succeeds.
- If authentication is cancelled or fails, remain on the current screen without partially presenting sensitive data.
- Adding a brand-new machine does not require a second sensitive-data authentication after the app itself has been unlocked, because no saved secret is being revealed. Saving remains protected by existing Keychain/storage behavior.

### Sensitive endpoint reveal gate

- Reuse the central authenticator and grace-window rules.
- Authenticate before changing a card’s reveal state to visible.
- Never pass the raw endpoint into the system authentication reason string.

## 4. Settings: app-lock preference

iOS does not expose an in-app switch that grants or revokes the system’s Face ID permission. Implement an **app security preference**, not a fake permission toggle.

Add a row in **Help & diagnostics**:

- Title on Face ID devices: `Require Face ID to open GNOMAD`
- Title on Touch ID devices: `Require Touch ID to open GNOMAD`
- Fallback title: `Require device authentication`
- Subtitle: `Locks GNOMAD when you leave the app and protects machine details.`
- Trailing control: iOS Toggle using the GNOMAD tangerine tint.

Behavior:

- Turning the preference on first performs a successful authentication; only then persist `true`.
- Turning it off also requires authentication; on failure/cancel, return the toggle to on.
- Store only the boolean preference in `UserDefaults`. Do not store biometric data or an authentication result.
- If authentication is unavailable because no passcode/biometry is configured, keep the preference off and show an actionable inline explanation.
- If iOS authorization/settings must be changed, provide an `Open iOS Settings` action using `UIApplication.openSettingsURLString`.
- The preference controls app-wide launch/foreground locking. Endpoint reveal and existing-machine details remain authenticated sensitive actions even if app-wide lock is off.
- The UI must explain that Face ID data is evaluated by iOS and is never received or stored by GNOMAD.

Add tests covering enable success, enable cancel/failure, disable success, disable cancel/failure, unavailable authentication, and persisted state restoration.

## 5. About GNOMAD website action and version display

The **About GNOMAD** Settings window is the one exception to Settings’ all-inert window controls.

### Full Screen control

- Minimize: inert gray.
- Full Screen/maximize-square: active tangerine.
- Close: inert gray.
- Tapping Full Screen opens `https://www.paperweighthq.com/gnomad` using the existing SwiftUI/openURL flow.
- The visual glyph remains the existing maximize-square to satisfy the requested window metaphor, but its accessibility label and hint must describe the real action:
  - Label: `Open GNOMAD website`
  - Hint: `Opens the GNOMAD product page in your browser.`
- Do not claim this control actually makes the About window full screen.

Extend `GnomadGroup` so a chrome-enabled group can receive explicit window-control states, or render About through `GnomadWindow` directly. Do not special-case the button with an overlay that bypasses the shared window component.

### Version

- Display only `CFBundleShortVersionString`, for example `Version 0.1.0`.
- Do not append `CFBundleVersion`; this removes the visible `(1)` build suffix.
- Keep `CFBundleVersion` in application metadata for builds and distribution. Only remove it from the About presentation.
- Add a small unit test for the display formatter or make the value injectable/testable.

## 6. Pair Host product URL

Update the one centralized URL:

```swift
GnomadLinks.productPage = URL(string: "https://www.paperweighthq.com/gnomad")!
```

Requirements:

- The Pair Host link continues to use `GnomadLinks.productPage`.
- The About Full Screen action also uses the same constant. Do not duplicate the URL literal.
- Update the stale comment that calls the URL a placeholder.
- Search the full repository for `gnomad.app` and remove/replace obsolete production references where they mean the GNOMAD product page. Do not rewrite unrelated historical prose without reason.
- Add a simple test asserting the exact HTTPS host and path if the current test architecture makes this practical.

## 7. In-session GNOMAD Node: edge and corner icon launcher

Replace the current large rounded text-row panel with a spatial launcher made from individual **opaque icon buttons**. The live remote desktop remains visible around the controls.

This implementation lives in native Objective-C/UIKit and has two mirrors that must remain behaviorally and, where currently required, byte-for-byte identical:

- `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPDiagnosticSessionViewController.m`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/ModebiFreeRDPDiagnosticSessionViewController.m`

Do not update only one target.

### Preserve the collapsed Node

- Keep the current 54 pt GNOMAD Node mark, dragging behavior, active rim, persistence, safe-area clamping, drag-versus-tap protection, and Reduce Motion handling except where four-edge snapping is explicitly changed below.
- Tapping the collapsed Node opens the icon launcher.
- Tapping the Node again closes it.

### Replace the expanded panel

Remove the visible GNOMAD header, close button, scroll view, text titles, detail labels, chevrons, row separators, and large enclosing glass panel from the normal expanded state.

Render six primary icon buttons, preserving the existing actions and order:

1. Desktop — `macwindow.on.rectangle`
2. Keyboard — `keyboard`
3. Input Mode — `hand.tap` or the current mode-specific symbol
4. Display — `display`
5. Session — `info.circle`
6. Disconnect — `rectangle.portrait.and.arrow.right`

The existing Utility Keys feature must remain reachable. Use a long press on the Keyboard icon to open the utility-key pad, and add an equivalent VoiceOver custom action named `Utility keys`. A normal tap continues to show/hide the iOS keyboard. Include a subtle haptic when the long press is recognized.

### Icon-button appearance

- Visible size: 44 × 44 pt minimum; do not shrink below this to force a layout.
- Shape: rounded square or circle, consistent across all six.
- Fill: fully opaque `surfaceDeep`/deep plum. No blur, glass, translucency, or text label in the normal launcher.
- Border: 1 pt lavender at restrained opacity.
- Shadow: compact and dark, sufficient to separate the button from bright remote content.
- Standard icons: lavender/ivory.
- Active/toggled state such as visible keyboard or selected input mode: tangerine fill or tangerine ring, while maintaining contrast.
- Disconnect: rose icon/ring and a distinct destructive accessibility trait/confirmation behavior.
- Press state: small opacity/scale change; respect Reduce Motion.
- Every button has a complete accessibility label, hint where useful, and dynamic value where relevant. Examples: `Keyboard, shown`; `Input mode, Touch Direct`.
- No always-visible text labels. Do not rely on icon meaning for VoiceOver.

### Four-edge snapping

The current drag release chooses only left or right. Replace it with four-edge snapping within the actual safe/usable viewport.

- Project the drag endpoint using the existing velocity approach.
- Compute distance to the safe left, right, top, and usable bottom edges.
- Snap to the closest edge while preserving the projected coordinate along that edge.
- The usable bottom must account for the home indicator and current keyboard height.
- Add a corner snap threshold of approximately 64–80 pt. When the projected center is within the threshold of two adjacent usable edges, snap exactly to that safe corner.
- Persist the normalized snapped position per orientation using the existing storage strategy. Clamp old persisted left/right positions safely after migration.
- Never place the Node or buttons under the Dynamic Island/notch, home indicator, keyboard, or outside the remote viewer’s usable bounds.

Represent the docking result explicitly, for example:

```text
left, right, top, bottom,
topLeft, topRight, bottomLeft, bottomRight
```

Do not infer launcher geometry repeatedly from ad-hoc frame comparisons.

### Launcher geometry by dock position

Use 44 pt buttons with approximately 6 pt spacing and an 8–10 pt gap from the Node. Calculate frames from the usable safe rectangle; do not hard-code iPhone dimensions.

- Left edge: one vertical column aligned to the left safe edge.
- Right edge: one vertical column aligned to the right safe edge.
- Top edge: one horizontal row aligned to the top safe edge.
- Bottom edge: one horizontal row aligned above the bottom safe edge/home indicator.
- Top-left corner: split the buttons into two arms forming a right angle—three extend right along the top edge and three extend down along the left edge.
- Top-right corner: three extend left along the top and three down along the right.
- Bottom-left corner: three extend right along the bottom and three up along the left.
- Bottom-right corner: three extend left along the bottom and three up along the right.

For non-corner edge positions, distribute buttons on both sides of the Node along the same edge when necessary to fit. Prefer balanced placement, then shift the complete sequence within safe bounds. Never overlap the Node, overlap buttons, or silently hide actions.

The logical/accessibility order remains Desktop, Keyboard, Input Mode, Display, Session, Disconnect regardless of their physical direction.

### Expansion and dismissal

- Animate buttons outward from the Node to their final edge positions with the existing 280 ms low-overshoot motion. Under Reduce Motion, use a ≤150 ms fade with no large translation.
- Keep the Node above the buttons and visibly active while open.
- Outside tap, Node tap, accessibility escape, session termination, rotation, keyboard geometry change, or beginning a Node drag closes the launcher.
- While open, a transparent interaction catcher may swallow outside taps, but do not dim the remote desktop with an opaque panel or leave a persistent scrim.
- Touches on buttons must never pass through to the remote desktop.
- After closing, direct remote input must resume immediately.
- Recalculate frames on rotation, safe-area change, and keyboard change. If a layout can no longer fit, close the launcher and clamp the Node rather than placing buttons offscreen.

### Subflows

Display, Session, Input Mode, and Utility Keys may continue opening their existing secondary panels/pickers. Anchor them near the initiating icon while clamping to the safe viewport. The new no-text rule applies to the primary open Node launcher, not to secondary panels that require explanatory choices or data.

Do not delete or stub any existing Node action.

## 8. Privacy and failure behavior

- Never log biometric outcome details more specific than needed for local debugging; never log a raw endpoint as part of an authentication event.
- Do not store biometric templates or attempt to access Face ID data. GNOMAD receives only LocalAuthentication success/failure.
- Do not make biometrics a prerequisite for connecting when the user has already unlocked the app, except where access to protected machine details is required.
- If LocalAuthentication is unavailable, the app must remain usable through the system device-authentication fallback where supported and must present a clear recovery path rather than an infinite prompt loop.
- Unit tests/previews use a fake authenticator and example documentation addresses such as `192.0.2.10`, never a real user address.
- The app-switcher/privacy shield must cover the native live RDP controller as well as SwiftUI dashboard screens.

## 9. Likely files to change

SwiftUI and app security:

- `apps/ios/ModebiUI/Sources/ModebiUI/App/RootView.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/App/ModebiAppState.swift` only if shared observable state belongs there
- new security files under `apps/ios/ModebiUI/Sources/ModebiUI/App/Security/`
- `apps/ios/ModebiUI/Sources/ModebiUI/Components/GnomadWindowChrome.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Components/GnomadFormControls.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Machines/MachinesScreen.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Machines/MachineListView.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Setup/SetupScreen.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Hosts/PairHostView.swift` only if link usage needs adjustment
- `apps/ios/ModebiUI/Sources/ModebiUI/Branding/GnomadLinks.swift`
- `apps/ios/Modebi/Info.plist`
- `apps/ios/ModebiLinuxApp/Info-overrides.plist`
- `apps/ios/project.yml` or packaging validation only as needed

Native Node mirrors:

- `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPDiagnosticSessionViewController.m`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/ModebiFreeRDPDiagnosticSessionViewController.m`

Tests/scripts:

- add focused biometric/privacy tests in the existing iOS test targets
- add pure geometry tests for Node docking and icon-frame placement; extract the calculations from the view controller if needed to make them deterministic
- update structural/mirror tests that assert Node UI content or byte identity

Do not rewrite unrelated FreeRDP source or transport code.

## 10. Required review states

Provide screenshots/previews or device captures for:

1. Your Machines compact: gray Minimize, orange Full Screen.
2. Your Machines expanded: orange Minimize, gray Full Screen.
3. On Ubuntu Desktop compact and expanded with the same alternating states.
4. Machine card with masked endpoint and eye button.
5. Machine card after successful reveal, followed by automatic re-mask.
6. Face ID privacy shield on cold launch/foreground.
7. Help & diagnostics with the dynamic app-lock toggle and explanatory copy.
8. About GNOMAD with active Full Screen website control and a version without build suffix.
9. Pair Host opening the exact Paperweight GNOMAD URL.
10. Node launcher docked at left, right, top, and bottom mid-edge.
11. Node launcher in all four corners, visibly forming the correct right angle.
12. Node launcher with keyboard open and with Reduce Motion enabled.
13. VoiceOver focus order for the Node icons.

Use documentation-only example endpoints in review artifacts.

## 11. Acceptance checklist

Machines windows:

- [ ] Compact state activates only Full Screen.
- [ ] Expanded state activates only Minimize.
- [ ] Compact previews remain visible and useful.
- [ ] Window states change independently.

Privacy and authentication:

- [ ] Raw endpoints are masked by default visually and for VoiceOver.
- [ ] Reveal requires successful device authentication and auto-hides.
- [ ] Existing-machine details cannot appear before successful authentication.
- [ ] App-lock enable and disable both require successful authentication.
- [ ] Cold launch/foreground lock works without recursive prompts.
- [ ] App-switcher content is covered, including a live RDP session.
- [ ] Authentication cancellation/failure never unlocks or reveals content.
- [ ] `NSFaceIDUsageDescription` is present in every final app target.
- [ ] Tests and previews use an injected fake authenticator.

Website and About:

- [ ] `GnomadLinks.productPage` is exactly `https://www.paperweighthq.com/gnomad`.
- [ ] Pair Host and About both use the centralized constant.
- [ ] About Full Screen is colored, functional, and accurately labeled for accessibility.
- [ ] About displays the marketing version without `(1)` or another build suffix.

GNOMAD Node:

- [ ] Expanded state contains opaque icon buttons and no primary text-row panel.
- [ ] All six existing primary actions still work.
- [ ] Utility Keys remains reachable by Keyboard long press and VoiceOver custom action.
- [ ] Node snaps to all four edges and all four corners.
- [ ] Left/right layouts are columns; top/bottom layouts are rows.
- [ ] Corner layouts split three-and-three into a safe right angle.
- [ ] Buttons never overlap, leave safe bounds, or cover system gesture regions.
- [ ] Rotation and keyboard changes recalculate or safely dismiss the launcher.
- [ ] Outside taps are swallowed while open; closing restores remote input immediately.
- [ ] Both native source mirrors remain synchronized.

Regression:

- [ ] Existing RDP/session lifecycle tests pass.
- [ ] Machine add/edit/delete/connect behavior still works.
- [ ] Pairing, host apps, Terminal, Files, Phone Display, and display restoration still work.
- [ ] VoiceOver, Dynamic Type, Reduce Motion, and safe areas remain supported.
- [ ] Device-only or unverified behavior is reported explicitly.

## 12. Explicit non-goals

- Do not encrypt or mutate the stored host value merely to implement display redaction.
- Do not implement a custom Face ID UI or handle biometric data directly.
- Do not claim the in-app switch changes iOS Face ID permission.
- Do not remove device-passcode recovery.
- Do not disconnect sessions solely because the privacy shield is visible.
- Do not turn section Full Screen into an actual device-wide full-screen mode.
- Do not change the remote Ubuntu desktop.
- Do not remove Node actions to make the edge layout easier.
- Do not replace the live viewer with a screenshot while the Node is open.

## 13. Primary Apple implementation references

- [`LAContext`](https://developer.apple.com/documentation/localauthentication/lacontext)
- [`LAPolicy.deviceOwnerAuthentication`](https://developer.apple.com/documentation/localauthentication/lapolicy/deviceownerauthentication)
- [`NSFaceIDUsageDescription`](https://developer.apple.com/documentation/bundleresources/information-property-list/nsfaceidusagedescription)
- [`UIApplication.openSettingsURLString`](https://developer.apple.com/documentation/uikit/uiapplication/opensettingsurlstring)

