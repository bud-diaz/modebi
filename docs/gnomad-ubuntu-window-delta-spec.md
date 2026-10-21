# GNOMAD Ubuntu-window UI refresh — corrective implementation brief

Status: implementation-ready delta specification  
Applies to: the existing GNOMAD iOS app in this repository  
Supersedes only: the Ubuntu-window work introduced in commit `04ad385`  
Does not supersede: `docs/gnomad-redesign-spec.md`, the GNOMAD design tokens, or existing product behavior

## Prompt for the coding agent

Implement this specification in the existing SwiftUI codebase. First inspect the current implementation and the three supplied reference photos. Use the photos only for visual language and layout—not for their filenames, settings values, usernames, or other depicted content.

This is a correction pass, not a new visual direction. Preserve the existing GNOMAD palette, typography, mascot, data models, connection flow, pairing logic, session history, accessibility support, and tab architecture. Replace the current underspecified “traffic-light card” treatment with a deliberate mobile interpretation of Ubuntu/GNOME application windows.

Do not stop after making the code compile. Add or update previews/fixtures for the states listed under “Required review states,” run the available validation/tests, and report any unverified device-only behavior.

## Why the existing result misses the target

Correct these specific problems rather than polishing around them:

1. The current title bar reads as macOS: three tiny traffic-light dots placed on the left. The references show Ubuntu/GNOME controls as substantial circular buttons on the **right**, ordered **minimize, maximize, close**.
2. The current Machines sections start fully closed, showing only a title bar. “Not fully opened by default” means a useful **compact preview**, not zero content.
3. The Not-Desk CTA was nested inside the “On Ubuntu Desktop” window. It must be a standalone card **between** the two Machines windows and remain visible even when either window is compact.
4. The window header is too short and the controls are too small. It looks like decoration attached to a GNOMAD card rather than recognizable GNOME window chrome.
5. Activity is generically black and uses the same tiny left-side controls. It should read immediately as an Ubuntu Terminal window, while still using real GNOMAD session data.
6. The visible third tab is currently named “Setup.” In this refresh its user-facing label and screen terminology are **Settings**. Internal enum or route names may remain unchanged if renaming them adds risk.

## Reference interpretation

Extract these characteristics from the photos:

- Photo 1, Files: dark charcoal app surface, broad rounded outer window, prominent top toolbar, orange folder/action accents, spacious grid rhythm.
- Photo 2, Terminal: aubergine terminal canvas, darker purple title bar, monospaced content, restrained green prompt, circular controls on the right.
- Photo 3, Settings: centered window title, circular minimize/maximize/close controls on the right, dark grouped settings surfaces, generous vertical spacing, orange only for active state.

Do **not** reproduce the reference content. Do **not** theme GNOMAD as stock Ubuntu orange/purple everywhere. GNOMAD’s existing aubergine, plum, tangerine, lavender, ivory, success, and danger tokens remain the brand palette.

## Shared Ubuntu window component

Refactor `GnomadWindowChrome.swift` into one reusable shell with explicit variants instead of inferring behavior from optional closures.

Suggested conceptual API (adapt names to existing conventions):

```swift
GnomadWindow(
  title: String,
  style: .standard | .terminal,
  controls: [.minimize(state/action), .maximize(inert), .close(inert/action)],
  content: ...
)
```

### Window anatomy

- Outer width: fill the content column.
- Outer corner radius: 20–22 pt continuous.
- Border: 1 pt using the existing subtle GNOMAD border token.
- Shadow: restrained raised-card shadow; do not add glow.
- Clip title bar and content as one window. There must be no gap between them.
- Title bar height: 52 pt.
- Title bar background: a derived dark charcoal/plum surface, visually distinct from the body.
- Body background: existing `GnomadPalette.surface`; terminal uses the terminal surface specified below.
- Divider below title bar: 1 pt, low-contrast.

### Title alignment

- Center the title geometrically in the full title bar, independent of the controls’ width.
- Use Geist semibold around 15–16 pt for normal windows.
- Use IBM Plex Mono around 13–14 pt for the terminal title.
- Truncate safely in the middle or tail before it collides with controls.
- Controls are always on the **right**. Never place them on the left.

### Window controls

Visual order from left to right: **minus, maximize-square, close-x**.

- Each visible circle: 34–36 pt.
- Each interactive hit target: at least 44 × 44 pt.
- Gap between circles: 6–8 pt.
- Right inset: 8–10 pt.
- Glyphs: simple Ubuntu-like `minus`, outlined square, and `xmark`; approximately 12–14 pt, medium/semibold.
- Inert controls: charcoal/gray circle with muted ivory/gray glyph. Render as noninteractive views, exclude them from VoiceOver, and do not attach gestures.
- Active minimize: GNOMAD tangerine circle with deep-aubergine glyph.
- Active Activity close/clear: danger/rose circle with a dark glyph. Its accessibility label is **Clear recent activity**, not Close.
- Do not use 12 pt traffic-light dots, red/yellow/green macOS colors, or the diagonal-arrow fullscreen icon.

Create explicit preview examples for:

1. all controls inert;
2. orange interactive minimize with inert maximize and close;
3. inert minimize/maximize with functional rose close/clear;
4. terminal style.

## Root navigation

Keep exactly three root destinations and the existing behavior, but use these visible labels:

1. Machines
2. Activity
3. Settings

Do not add window chrome around the global GNOMAD header or bottom tab bar. The windows are the content sections inside each tab.

## Machines tab

The order is non-negotiable:

1. GNOMAD screen header
2. “Your Machines” Ubuntu window
3. Not-Desk CTA, only for a selected/saved host whose companion is not paired
4. “On Ubuntu Desktop” Ubuntu window

The CTA must not be inside either window.

### “Your Machines” window

- Exact visible title: **Your Machines**.
- Controls: orange functional minimize; inert maximize; inert close.
- Default first-appearance state: **compact preview**, not title-bar-only and not fully expanded.
- Expanded state: show the complete existing machine list and add-machine affordance.
- The orange minimize control toggles compact ↔ expanded. Update its accessibility label to **Expand Your Machines** or **Minimize Your Machines** according to state.
- Use the existing GNOMAD motion tokens and Reduce Motion behavior.

Compact preview rules:

- If machines exist, show one useful condensed machine preview: active/preferred machine name, truthful availability, and its existing primary connection action. Below it show a quiet “N more machines” summary when applicable.
- If there are no machines, show a compact empty message and the existing Add a machine action.
- Do not implement compact mode by wrapping a clipped full list in a nested `ScrollView`.
- Do not hide all content in the default state.

### Not-Desk CTA

Show when there is a current saved host and `companionCoordinator.isPaired == false`.

- Position: standalone, full-width card between the two windows, with 16–20 pt vertical separation.
- It is not another fake window.
- Lead with the benefit rather than implementation jargon.
- Visible copy:
  - Eyebrow: `What Desk?`
  - Title: `NOT-DESK.`
  - Body: `Pair GNOMAD Host to create a dedicated Ubuntu display for your iPhone, plus access host apps, Terminal, and Files.`
  - Button: `Set up Not-Desk`
- The button must open the existing `PairHostView` route/sheet.
- Use a small phone/display glyph or existing GNOMAD illustration, not a stock marketing image.
- The CTA must remain visible when either adjacent window is compact.
- Hide it immediately after pairing succeeds.

### “On Ubuntu Desktop” window

- Exact visible title: **On Ubuntu Desktop**. If useful, place the sanitized host name in body metadata, not in the title.
- Controls: orange functional minimize; inert maximize; inert close.
- Default first-appearance state: compact preview.
- Paired compact preview: show the first row (up to four) of the existing host app/file/terminal destinations and a quiet count for additional items.
- Unpaired compact preview: show a short locked/unavailable explanation, but do not duplicate the full CTA or another primary pairing button inside the window.
- Expanded state: show the complete existing app grid and search behavior.
- Avoid nested vertical scrolling inside the root vertical `ScrollView`; render purpose-built compact and expanded layouts.

### Machines behavior to preserve

- One tap connect behavior and duplicate-request protection.
- Edit/delete/add machine flows.
- Real availability states and refresh behavior.
- Existing host-app launch, Terminal, and Files actions.
- No fake thumbnails, host metadata, or capabilities.

## Activity tab: Ubuntu Terminal treatment

Render Recent Activity as one unmistakable Ubuntu Terminal window.

### Chrome

- Terminal window title: `gnomad@iphone: ~/activity` or another stable local label; do not expose private host data in the title.
- Title uses IBM Plex Mono.
- Controls on the right in this order:
  - minimize: inert gray;
  - maximize: inert gray;
  - close: functional rose clear-history action when history exists, inert gray when empty.
- Tapping the close control opens the existing destructive confirmation dialog. Never clear immediately.
- Confirmation copy must make clear that saved machines are unaffected.

### Terminal body

- Background: deep Ubuntu-terminal aubergine (`#2C001E` or a named derived token with equivalent contrast), not pure black.
- Padding: 16 pt.
- All log content: IBM Plex Mono.
- Each real history entry is a two-part command/output block:

```text
gnomad@iphone:~$ connect "Machine name"
→ cancelled · Oct 20, 11:42 PM · 12s
```

- Prompt/username: success green.
- `$` and/or caret accent: ivory/tangerine as needed for legibility.
- Command: ivory.
- Timestamp and duration: muted text.
- Outcome color and exact copy:
  - connected with no end: `connected`
  - ended session: `session ended`
  - failed: `couldn’t connect`
  - cancelled: `cancelled`
- Escape or safely quote machine names; never make a name look like executable terminal syntax.
- Add a subtle divider or 12–16 pt gap between entries; do not turn entries back into cards.
- Preserve newest-first history order.

Empty state:

- Keep the terminal canvas.
- Show a real prompt followed by `No recent sessions yet.` in muted monospace text.
- A small GNOMAD mascot is optional only if it does not stop the surface from reading as a terminal.

## Settings tab

The user-facing tab and screen are **Settings**, even if internal symbols remain `SetupScreen` or `.setup`.
The display-mode row is labeled **Not-Desk**. When available, its subtitle is
`Creates a dedicated Ubuntu display for this iPhone. Ending the session restores your original display setup.`
When unavailable, its subtitle is
`Requires a paired GNOMAD Host with display support. Ordinary mirrored RDP remains available.`
The unpaired-host row describes pairing as unlocking host apps, terminal, files and Not-Desk.
These are presentation changes only: keep the existing availability gate and persisted preference.

Every existing top-level group is its own Ubuntu/GNOME-style window:

- Connections
- Viewer
- Help & diagnostics
- About GNOMAD

For every Settings window:

- Use the common 52 pt title bar and right-aligned controls.
- Show minimize, maximize, and close as gray/inert controls.
- None of the three controls may be a `Button`, respond to a tap, enter the accessibility tree, or change appearance on press.
- Keep the body fully open; Settings windows are not collapsible.
- Preserve all existing rows, toggles, pickers, pairing/unpairing, Node reset, diagnostics, version, and About content.
- Style the bodies with the visual rhythm of GNOME Settings: clear row grouping, 12–16 pt internal spacing, subtle separators, generous space between windows.
- Do not put each individual row in its own window.

## Pair Host screen

Keep the existing navigation and pairing behavior. Before the pairing-code input, add a compact installation/pairing guide in this exact information order:

1. `Install GNOMAD Host on your Ubuntu computer.`
2. `Open Terminal and run:` followed by a distinct monospace command pill containing `gnomad pair`.
3. `Enter the one-time code shown in Terminal below.`

Below the steps, add a real link labeled **View the GNOMAD installation guide** using the centralized `GnomadLinks.productPage` URL. Keep the URL in one source file with a clear TODO if the final product-page URL is not yet confirmed; do not scatter or invent additional URLs.

Pairing input requirements:

- The guide must appear before the field at all Dynamic Type sizes.
- Code field uses IBM Plex Mono, accepts paste, uses appropriate capitalization, and retains existing validation/loading/error/success behavior.
- Render `gnomad pair` as code, not a sentence containing visible Markdown backticks.
- The primary Pair button remains reachable when the keyboard is visible.
- Do not dismiss success before the user can read the paired capabilities.

## Accessibility and responsive behavior

- Interactive controls have at least 44 × 44 pt hit targets even when the visible circle is 36 pt.
- Inert decorative controls are hidden from VoiceOver.
- Dynamic Type must not make titles overlap controls. At very large sizes, keep the title one line and allow body text/rows to grow vertically.
- Respect Reduce Motion for compact/expanded transitions.
- Do not communicate active/inert state only by color: active controls need correct accessibility labels and inert controls must truly be noninteractive.
- Support smaller and larger iPhones without hard-coded screenshot widths.
- Keep the root page as the only vertical scroller where practical; avoid scroll views nested inside compact windows.

## Files likely to change

- `apps/ios/ModebiUI/Sources/ModebiUI/Components/GnomadWindowChrome.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Components/GnomadFormControls.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Components/GnomadTabBar.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Machines/MachinesScreen.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Machines/AppGridView.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Activity/ActivityScreen.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Setup/SetupScreen.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Features/Hosts/PairHostView.swift`
- `apps/ios/ModebiUI/Sources/ModebiUI/Branding/GnomadLinks.swift` only if link handling needs correction
- Design-system token files only for reusable semantic tokens; do not duplicate unexplained color literals across screens

Do not rewrite unrelated RDP, pairing, storage, or viewer code.

## Required review states

Provide previews or screenshots at an iPhone portrait size for all of these:

1. Machines, one saved unpaired host, both windows in default compact state, CTA visible between them.
2. Machines, paired host, both windows compact, CTA absent.
3. Machines, several hosts, “Your Machines” expanded.
4. Machines, paired host with several apps, “On Ubuntu Desktop” expanded.
5. Activity with connected, failed, and cancelled sessions.
6. Activity empty state.
7. Settings showing at least two inert-chrome windows in one viewport.
8. Pair Host before pairing, with guide, command pill, product link, code field, and Pair button.
9. One large-Dynamic-Type preview for Machines or Pair Host.

## Acceptance checklist

- [ ] No root content window has left-aligned traffic-light controls.
- [ ] All window controls are recognizable 34–36 pt circular GNOME controls, in right-side order minus / square / x.
- [ ] Settings controls are visibly gray and truly inert.
- [ ] Machines minimize controls are orange and functional.
- [ ] Both Machines windows show useful content on first appearance while remaining visibly compact.
- [ ] The default Machines implementation does not use a clipped nested scroll view.
- [ ] The Not-Desk CTA is physically between the two windows and opens Pair Host.
- [ ] The CTA disappears after successful pairing.
- [ ] Activity reads as an Ubuntu Terminal at a glance.
- [ ] Activity close invokes confirmed clear-history behavior and has the correct accessibility label.
- [ ] Terminal entries use only real session-history data.
- [ ] The visible third tab says Settings.
- [ ] Pair Host shows the three-step guide before its field and renders `gnomad pair` as code.
- [ ] The installation link comes from one centralized URL constant.
- [ ] Existing machine, connection, app-launch, terminal, files, settings, pairing, and history behavior still works.
- [ ] Available automated validation passes; device-only gaps are reported explicitly.

## Explicit non-goals

- Do not change the live remote Ubuntu desktop or inject GNOMAD styling into it.
- Do not redesign onboarding, connection progress, the remote viewer, or the GNOMAD Node in this pass.
- Do not add fake fullscreen/minimize behavior to Settings or Activity.
- Do not use macOS red/yellow/green traffic lights.
- Do not replace working controls with a static screenshot.
- Do not invent machine states, session entries, capabilities, links, or successful pairing.

