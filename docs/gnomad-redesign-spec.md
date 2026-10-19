GNOMAD Redesign Specification

Document: gnomad-redesign-spec.md
Version: 1.0.0
Status: Implementation-ready visual and interaction contract
Product: GNOMAD, GNOMAD’s Not On My Actual Desk
Reference image: docs/gnomad-redesign-mockup.png (the GNOMAD visual concept sheet supplied with this specification)
Primary platform: iPhone / iOS, portrait-first
Scope: iOS app brand, connection dashboard, session transitions, remote desktop viewer overlay, settings and states. Do not re-theme the remote Ubuntu OS.

> **Implementation priority:** The concept sheet is the visual north star. This document resolves its stylized/illustrative details into reproducible UI and behavior. Where the concept image depicts impossible, inconsistent, or illustrative text, use the explicit values and behaviors here. Preserve all existing functional remote desktop features unless this specification explicitly changes their presentation. Do not replace working RDP, touch mapping, session management, pairing, or viewport logic with mock functionality.

────────

0. Non-negotiable design and implementation rules

1. GNOMAD is a native-feeling iOS remote-desktop app, not a replacement OS. The app dashboard may resemble a small mobile operating environment; the connected Ubuntu desktop must remain Ubuntu.
2. Use the Living Terminal mascot, not a literal gnome, human, animal, or garden-gnome illustration. The hood is its entire body; it has a black terminal face and two detached feet. No arms by default.
3. Use Deep Aubergine / Muted Plum / Tangerine / Lavender / Ivory as the core brand palette. Do not substitute generic blue, green, or stock iOS gradients.
4. Use Geist for primary interface text and IBM Plex Mono for technical data, status lines, hostnames, and short terminal-inspired labels. Bundle legally licensed fonts or use a documented closest fallback while retaining typography metrics.
5. The dashboard uses GNOMAD branding. The remote desktop viewer has no persistent header, bottom navigation, branded wallpaper, or decorative frame. The only in-session GNOMAD UI is the movable, collapsible GNOMAD Node and transient system notices.
6. The desktop must be rendered into the measured usable viewport, excluding actual system/host-app obstructions and the iOS home indicator. Do not simply crop a landscape frame and call it mobile orientation. Retain correct input-coordinate mapping.
7. Existing tap-as-direct-selection behavior remains primary. A separate precision-pointer mode may be available, but it is not the default and must not silently replace direct-touch behavior.
8. One tap on an available machine card or its Connect button begins connection. Tapping the machine settings affordance opens details and must not connect.
9. Every progress label must correspond to a real application state. Never simulate successful discovery, authentication, connection, or desktop adaptation.
10. All visible controls must be functional, accessible, and state-driven. Do not implement the screenshot as a single static image or use placeholder controls in the shipped interface.
11. Build for iPhone portrait first, then accommodate other supported device sizes and orientations. Respect Dynamic Type, reduced motion, VoiceOver, safe areas, and contrast.
12. No app-wide GNOMAD visual changes should be injected into the remote Ubuntu desktop. Any future companion theme is out of scope.

0.1 Source-of-truth order

1. This document’s explicit design tokens, interaction rules, and acceptance criteria.
2. Existing working app architecture, connection/session safety rules, and platform APIs.
3. Supplied GNOMAD concept sheet for artistic composition, character silhouette, gradients, atmosphere, and spacing rhythm.
4. Native iOS conventions where this specification is silent.

If a technical conflict makes exact behavior impossible, preserve working functionality and document the conflict in the implementation report. Do not silently change product requirements.

0.2 What the concept sheet depicts

The reference is a landscape brand board with: (a) a large GNOMAD mascot and wordmark at upper left; (b) five mascot expressions across the upper center; (c) an app icon at upper right; (d) seven palette swatches and two type specimens; (e) five iPhone screens showing dashboard, connection, adaptation, live remote desktop, and expanded Node; and (f) six mascot-led status/empty-state vignettes across the bottom. It is not itself an in-app screen or a pixel-accurate mobile layout. Reconstruct each individual screen using the design system below.

────────

1. Product and brand positioning

Product name: GNOMAD (always uppercase in brand wordmark; normal capitalization in prose is acceptable).
Recursive expansion: GNOMAD’s Not On My Actual Desk (apostrophe and capitalization exactly as written).
Primary tagline: The desktop isn’t a place.
Personality: clever, welcoming, mildly absurd GNU/Linux heritage, technically credible, low-friction.
Brand behavior: playful before connection; calm and nearly invisible during remote work.

1.1 Copy rules

• Do not call the product “Modebi” anywhere in user-facing strings, icons, app metadata, or onboarding after migration.
• Avoid unsupported promises such as “instant,” “secure,” or “optimized” unless implementation actually provides those guarantees.
• No jokey copy in security alerts, destructive confirmation, permission requests, or diagnostic errors. Make those clear and actionable.
• Use sentence case for normal interface copy; use uppercase monospace for brief technical headings/status labels.
• Preferred dashboard title: YOUR MACHINES.
• Preferred action: Connect (button may include a right arrow icon).
• Machine names are user-configured host labels; PAL and WORKSTATION are examples only, not hard-coded default devices.

────────

2. Color system: GNOMAD OS

2.1 Canonical opaque colors

|Token            |Hex      |RGB          |Required role                                    |
|-----------------|---------|-------------|-------------------------------------------------|
|`color.bg`       |`#211A2E`|33, 26, 46   |Default application background                   |
|`color.surface`  |`#342A43`|52, 42, 67   |Cards, modal panels, grouped content             |
|`color.primary`  |`#FF9A55`|255, 154, 85 |Connect actions, active selection, progress      |
|`color.secondary`|`#B6A3E3`|182, 163, 227|Secondary accents, inactive linework, mascot feet|
|`color.text`     |`#FFF8EF`|255, 248, 239|Primary foreground                               |
|`color.success`  |`#A6DFA3`|166, 223, 163|Available / connected                            |
|`color.danger`   |`#F08B96`|240, 139, 150|Offline / disconnected / error                   |

2.2 Derived functional colors

|Token                |Value                  |Role                                          |
|---------------------|-----------------------|----------------------------------------------|
|`color.surfaceRaised`|`#40334F`              |Elevated controls and highlighted machine card|
|`color.surfaceDeep`  |`#191322`              |Dark face panels, deep overlays               |
|`color.textSecondary`|`#C8BDD8`              |Secondary labels                              |
|`color.textMuted`    |`#A99CB9`              |Metadata and disabled informational text      |
|`color.border`       |`#675477`              |Subtle card outlines                          |
|`color.borderStrong` |`#9576AC`              |Selected/focused boundaries                   |
|`color.black`        |`#100D16`              |Mascot face and strong shadows                |
|`color.scrim`        |`rgba(12, 8, 20, 0.66)`|Viewer popover backdrop if needed             |
|`color.white`        |`#FFFFFF`              |Small high-contrast highlights                |

Colors must be declared as reusable tokens, never copied as unexplained literals across screens. Functional status should also be communicated in text/icons, not color alone.

2.3 Gradients and shadows

• Background gradient: linear 165°, #211A2E at 0%, #1A1425 at 65%, #120F1C at 100%. Use subtly; no distracting neon wallpaper behind controls.
• Mascot hood gradient: linear 135°, #FFD09A 0%, #FF9A55 37%, #EF8269 62%, #B6A3E3 100%. The lavender occupies the lower-left / lower edge, tangerine dominates top/right.
• Primary button gradient: linear 100°, #FFAE6B 0%, #FF9A55 65%, #FF8B53 100%.
• Raised card shadow: 0 8px 24px rgba(8,5,16,.28) in logical CSS-like points; adapt to native shadows.
• Mascot glow: restrained 0 0 18px rgba(255,154,85,.18). Do not make every icon glow.
• Node shadow: 0 8px 24px rgba(0,0,0,.45) plus 1px lavender rim at 40% opacity.
• Keep text surfaces opaque enough for accessibility. Blur is optional decoration, not a substitute for readable contrast.

2.4 Contrast

For normal-sized text target WCAG AA 4.5:1; for large text and non-text controls target 3:1 where applicable. The orange primary fill should use dark #211A2E text, not white. If any listed decorative colors fail contrast on their assigned surface, adjust the foreground or add a solid backing without changing the canonical palette tokens.

────────

3. Typography

|Style        |Family       |Size (pt)|Weight|Line height|Tracking|Usage                               |
|-------------|-------------|--------:|------|----------:|-------:|------------------------------------|
|`display`    |Geist        |34       |800   |39         |-0.7    |Brand splash / large marketing title|
|`screenTitle`|Geist        |26       |750   |31         |-0.4    |Primary screen headings             |
|`cardTitle`  |Geist        |19       |700   |24         |-0.2    |Machine names                       |
|`body`       |Geist        |15       |450   |21         |0       |Main descriptions                   |
|`bodyStrong` |Geist        |15       |650   |21         |0       |Emphasized details                  |
|`caption`    |Geist        |12       |450   |17         |0       |Secondary text                      |
|`button`     |Geist        |15       |700   |19         |0       |Actions                             |
|`eyebrow`    |IBM Plex Mono|12       |600   |16         |+1.1    |`YOUR MACHINES`                     |
|`technical`  |IBM Plex Mono|12       |500   |17         |+0.1    |OS version, network labels          |
|`status`     |IBM Plex Mono|11       |600   |15         |+0.6    |Connection progress labels          |

Use actual native points rather than assuming screenshot pixels equal device points. Respect user font scaling; layouts should expand or scroll, never truncate critical actions. Uppercase headings use typography transformation rather than storing transformed localized strings where localization may require another convention.

────────

4. Layout foundations

4.1 Spacing scale

space.1=4, space.2=8, space.3=12, space.4=16, space.5=20, space.6=24, space.8=32, space.10=40, space.12=48 points.

4.2 Radii

• Small chips and compact icon tiles: 10pt.
• Standard buttons: 14pt.
• Machine cards: 20pt.
• Larger panels: 24pt.
• App icon outer shape: follow iOS icon mask; artwork itself uses rounded internal geometry.
• Floating Node collapsed: circular.
• Mascot hood: custom vector path, not a stock triangle with rounded corners.

4.3 Borders and iconography

• Card outlines: 1pt color.border at 55% opacity.
• Selected/focused card outline: 1.5pt color.borderStrong.
• Icon stroke: 1.75pt at 24pt icon canvas, round caps and joins.
• Icons must come from one coherent family or custom SVG/PDF vector set. Do not mix emoji with platform glyphs.
• Use SF Symbols for standard system actions where consistent, but custom-draw GNOMAD mascot, Node, and app symbol.
• Interactive hit targets: at least 44 × 44pt.

4.4 iPhone geometry and safe areas

Use measured safeAreaInsets, actual available layout bounds, and the existing viewer’s known top obstruction. Do not hard-code a 47pt top inset, 34pt bottom inset, or fixed 390pt width. On the previously discussed iPhone 14, the desktop must begin below the non-removable gray/top overlay and end above the home-indicator safe area. The GNOMAD Node can move through the remaining viewer space, including regions previously occupied by an expanded toolbar when collapsed.

Dashboard: full-window branded background; contents inside safe area; scrollable center; navigation at bottom within safe area.
Viewer: remote pixels occupy exactly the actual unobstructed viewport; preserve input and display aspect correctness; Node floats inside this viewport.
Landscape / iPad: responsive adaptation, not stretched phone screenshot. Retain remote-session behavior and functional controls.

────────

5. Brand symbol, mascot, and app icon

5.1 Living Terminal mascot: canonical geometry

Create an editable vector master on a 128 × 128 unit coordinate system. All variations derive from this master. The following geometry is the target silhouette; fine path control points may be adjusted by up to 3 units to visually match the reference sheet.

• Hood/body occupies approximately x=21..107, y=10..104.
• Top forms a soft asymmetrical peak around (67,10), not a sharp triangular point. Right shoulder is rounder and slightly fuller than left.
• The silhouette broadens toward the lower third, then turns inward to form a compact tapered base. Overall outline reads like a rounded triangular hood or living cursor.
• Hood ring has approximately 11–15 units visual thickness around a central black face. Fill uses the specified hood gradient; no photographic textures.
• Face is an inset near-black rounded triangular/oval cavity, roughly x=38..92, y=42..91, with a soft organic outline. It should not look like a separate square monitor.
• Face contains one white terminal prompt: >_. The > is two short thick strokes, the _ is a short horizontal bar. Face marks must remain legible when mascot is rendered at 48pt.
• Feet: two disconnected rounded blobs, positioned near x=38..52, y=109..119 and x=77..93, y=107..118. Left lavender, right tangerine. A 5–8 unit air gap separates feet from hood; no legs or arms.
• No mouth, nose, beard, hat brim, human hands, or conventional cartoon eyes. The prompt itself is the face.
• Character should be friendly and slightly odd, not childish or plush-toy-like.

Responsive artwork rule: At sizes under 32pt, use the simplified hood symbol without feet, and enlarge the prompt to retain clarity. At 32–63pt, use simplified hood + prompt; at 64pt and above, show complete mascot with feet.

5.2 Expression/state variants

Create vector variants from the same hood shape, palette, and proportions:

|State    |Face / posture                                            |Motion / accents                                     |Usage                          |
|---------|----------------------------------------------------------|-----------------------------------------------------|-------------------------------|
|`default`|`>_`, neutral                                             |Feet level                                           |Brand master                   |
|`walking`|`>_`, slight body lean                                    |Feet alternate positions, short orange motion strokes|Searching / discovery          |
|`happy`  |Prompt can subtly tilt; hood leans forward                |2–3 short tangerine celebratory marks                |Machine found / success        |
|`curious`|`>_` with small external `?`                              |Tiny lavender question mark above right side         |Help / onboarding              |
|`sleepy` |Two small curved closed-eye marks **only in this variant**|Hood subtly lowers                                   |Idle / inactive                |
|`sad`    |Small worried face mark; preserve dark face               |Hood slightly droops                                 |Empty state / recoverable error|

Use static SVG/PDF versions and optional animations. Do not create six unrelated characters. In status screens, animation should be subtle and never interfere with progress text.

5.3 Primary logo

• Full lockup: complete mascot left, uppercase GNOMAD wordmark right, expansion as small line below wordmark.
• Mascot height relative to wordmark cap height: approximately 1.4×.
• Wordmark: Geist ExtraBold (or weight 800), ivory, tightly but legibly spaced, no stretched letters.
• Expansion: GNOMAD’s Not On My Actual Desk. in 11–12pt letterspaced technical type where size permits. Use the exact acronym expansion; trailing period is permitted only in descriptive lockup, not app metadata.
• Compact lockup: mascot symbol + GNOMAD, omit expansion below 220pt available width.
• Monochrome lockup: all-white or all-dark for limited-color uses.

5.4 App icon

• iOS app icon artwork: 1024 × 1024px square source, no pre-applied iOS corner mask.
• Background: deep plum/aubergine, gentle radial light toward upper center, subtle darker vignette.
• Central simplified hood symbol occupies 68–74% of width and 67–75% of height; centered optically, slightly above true vertical center.
• Use tangerine-to-lavender hood gradient, black face, ivory >_ prompt.
• For app icon, omit detached feet unless legible at 60px. The reference icon primarily emphasizes the hood, not the feet.
• No letters, text labels, glossy fake-device bezel, iOS status bar, or baked-in rounded-square border.
• Supply 1024px raster and vector source. Generate standard platform icon sizes via asset pipeline.

5.5 GNOMAD Node symbol

Use the same simplified hood symbol as the app icon, with a legible face at 20–24pt. This visually connects the logo, loading mascot, and in-session controls. Do not use a generic ellipsis as the default Node symbol.

────────

6. Information architecture

6.1 Root tabs

Exactly three top-level dashboard destinations, matching the concept:

1. Machines: default landing, saved hosts, connection entry point.
2. Activity: actual recent session history and actionable session events; empty state if none exists. Do not invent telemetry.
3. Setup: pairing/configuration, app preferences, help/about, diagnostics and accessibility options.

Navigation is visible on non-session dashboard pages only. While connected, hide root tab bar completely.

6.2 Route/state map

AppLaunch → Machines → Connecting → Adapting → Viewer → (NodeExpanded ↔ Viewer) → DisconnectConfirmation → Machines.

Alternative branches: Machines → AddMachine → Machines; Machines → MachineDetails → Machines; Connecting → Failure → Retry/Machines; Viewer → Reconnecting → Viewer/Failure; Machines ↔ Activity ↔ Setup.

Do not create a separate permanent “GNOMAD OS home” that adds an unnecessary tap before Machines.

────────

7. Screen 1: Machines dashboard

7.1 Overall composition

Reference: first phone in concept sheet. Use an aubergine gradient background, generous vertical breathing room, left-aligned content, plum cards with subtle lavender outlines, and an orange Connect CTA. A compact brand lockup appears near the top; a bottom tab bar stays anchored within the safe area.

7.2 Layout, iPhone portrait

• Outer horizontal content padding: 20pt.
• Header top padding inside safe area: 16pt.
• Header row height: 52pt minimum.
• Header left: small mascot symbol 40 × 40pt, 10pt gap, wordmark GNOMAD 22pt bold, expansion beneath 9–10pt secondary text. If expansion cannot fit, use compact lockup instead of truncating to nonsense.
• Header right: Settings gear in a 44 × 44pt hit target; opens Setup.
• Header to section heading gap: 32pt.
• YOUR MACHINES: 12pt uppercase IBM Plex Mono, lavender/ivory, tracking +1.1pt.
• Section heading to first card gap: 12pt.
• Card stack gap: 12pt.
• Add machine affordance after last card: 52pt minimum height.
• Main content scrolls if cards exceed viewport; tab bar stays visible.

7.3 Machine card anatomy

Available/selected example card (height approximately 160–180pt, responsive to text):

• Background color.surfaceRaised; 20pt radius; 1pt lavender border at 50% opacity.
• Padding 12pt.
• Upper content row: optional small desktop thumbnail at left, 72 × 72pt with 12pt radius; metadata column at right. Thumbnail can be a locally captured authorized preview if available, otherwise use a static abstract GNOMAD machine glyph. Do not show fake screenshots as real machine previews.
• Machine label: PAL example, 19pt bold ivory, one or two lines max.
• OS descriptor: Ubuntu 24.04 LTS example, 12pt secondary. Populate from actual saved metadata when known; otherwise Linux machine or Remote machine, not a fabricated OS version.
• Availability row: 7–8pt success dot + Available, Offline, Unknown, or Checking… in 12pt.
• Settings affordance: separate 44pt tap target, not nested ambiguously inside whole-card Connect target.
• Primary action: full-width 44–48pt orange gradient button with dark label Connect and right arrow. Button bottom margin 0.
• The card itself may initiate connection on tap, except on child settings button or other explicit controls. Prevent duplicate connection requests from double taps.

Offline card: subdued plum surface, rose dot, Offline, no misleading active Connect CTA. Show Details or Retry check only if actually supported; tapping card opens details, not a doomed automatic session.

Unknown status: Status unknown; connection may still be allowed if the user has a saved endpoint. Do not conflate inability to probe with definitely offline.

7.4 Add machine

Dashed lavender outline at ~45% opacity, 16pt radius, centered plus icon and Add another machine. Opens existing add-host/pairing workflow; do not regress its validation, credentials, or network handling. First-run empty state uses the mascot and CTA Add a machine.

7.5 Bottom tab bar

• Background: #241B31 with subtle top border #554365 at 45% opacity.
• Height: 56pt plus safe-area bottom inset.
• Three equally spaced destinations, each with 22pt icon above 10–11pt label.
• Selected icon and label: tangerine; unselected: muted lavender.
• Labels: Machines, Activity, Setup.
• Active indicator may be a small orange dot or short underline; avoid thick filled pills.

7.6 Empty and loading dashboard states

• No saved hosts: mascot at 96–120pt, heading Your desk is looking a little empty., body Add a machine to take your desktop somewhere else., primary Add a machine button.
• Host list loading: preserve stable skeleton card dimensions; no invented Available status.
• Error loading saved hosts: plain-language error and Retry action, preserve local data.
• No network: clear banner explaining network-dependent actions; saved machines remain visible.

────────

8. Screen 2: Connecting

8.1 Composition

Reference: second phone. Deep aubergine background with mascot above a vertical step timeline, active tangerine indicator, inactive lavender rings, monospace uppercase stage labels, and a low anchored Cancel button.

• Hide bottom tabs.
• Keep native status bar safe and readable.
• Mascot: 100–120pt wide centered horizontally, top around 14% of usable height; use walking/searching variant.
• Progress timeline: left-aligned in a centered content column max width 300pt, starting around 39% of usable height; 5 steps spaced 42–52pt.
• Active step dot: 14pt tangerine fill; inactive: 14pt lavender outline; completed: lavender/tangerine check or filled dot.
• Timeline connector: 1.5pt muted lavender line.
• Active label: tangerine 12pt IBM Plex Mono semibold; other labels: muted lavender 11–12pt.
• Cancel button: bottom of safe content area, 48pt height, lavender outline, plum background, ivory text; 24pt bottom breathing room.

8.2 Canonical stages and truthful mapping

|Visual stage              |Required actual event                                                  |
|--------------------------|-----------------------------------------------------------------------|
|`LOCATING MACHINE...`     |Resolving/reaching selected saved endpoint or performing real discovery|
|`<HOST> FOUND.`           |Endpoint resolved/reachable, not necessarily authenticated             |
|`NEGOTIATING SESSION...`  |Real transport/authentication/RDP negotiation                          |
|`ADAPTING DESKTOP...`     |Remote display size/viewport/input configuration actually being applied|
|`YOU'RE NOT AT YOUR DESK.`|Session ready for input and first usable frame displayed               |

A stage may be skipped if underlying transport does not expose it; never pause artificially to show every stage. If a stage cannot be distinguished from another, combine them honestly rather than fabricate progress. Mask sensitive endpoint data. On failure, show the specific recoverable reason and retry guidance.

8.3 Cancel

Cancel terminates pending connection safely, cleans up transport, prevents late callbacks from opening a session, and returns to the previous Machines state. Show Cancel immediately while pending. Accessibility announcement should reflect the current stage, not read the entire timeline repeatedly.

────────

9. Screen 3: Adapting desktop transition

Reference: third phone. A stylized landscape desktop card rotates/morphs into a portrait-shaped window while the mascot perches above or beside it. Keep this visual illustrative, not a second remote desktop session.

• Background matches Connecting.
• Center illustration bounds: max 300 × 260pt.
• Mascot size: 72–96pt.
• Landscape desktop frame: rounded 14pt, lavender 1.5pt stroke, plum fill, optional abstract aubergine/orange mountain artwork; do not claim to show a live preview unless it is actually rendered from session.
• Portrait destination frame: outline approximately 110 × 190pt, behind/overlapping landscape frame, slight perspective allowed.
• Heading: ADAPTING DESKTOP... centered, IBM Plex Mono 12pt semibold.
• Supporting line: Preparing your screen and input (avoid unverified “optimizing”).
• If measurable progress exists, use 4pt high tangerine progress bar with real progress; otherwise use an indeterminate moving segment and no percentage.
• Once first usable frame is ready, transition immediately to Viewer. Do not impose artificial wait time.

Animation: 350–550ms total for visual transform, ease-in-out; avoid a looping high-motion effect. With Reduce Motion enabled, use a crossfade under 150ms and static icon.

────────

10. Screen 4: Remote desktop viewer

10.1 Primary rule

The remote Ubuntu desktop fills the actual unobstructed viewport, with no permanent GNOMAD chrome. The fourth phone in the reference shows the Ubuntu desktop with dock, wallpaper, top bar, and a small Node near bottom-right. These desktop contents are illustrative and must come from the actual remote machine, not be rendered by GNOMAD.

10.2 Viewport sizing and remote geometry

1. Measure the container bounds after iOS safe-area and any non-removable overlay deductions. The user’s previously observed top gray bar is an obstruction and must not cover remote desktop content.
2. Compute the target logical display dimensions from the usable viewport and effective pixel scale supported by the remote session.
3. Request/update the remote display to a portrait-appropriate resolution if the server and RDP stack support dynamic resizing.
4. If remote resolution cannot be changed, offer explicit Fit, Fill, and 1:1 display policies. Default to Fit to avoid hiding controls. Show any unavoidable letterboxing intentionally rather than silently cropping content.
5. Maintain the complete forward and inverse coordinate transforms for touch-to-remote input under scaling, offsets, rotation, keyboard presentation, and zoom.
6. Recompute geometry when safe areas, orientation, app window, keyboard, or viewer overlays change. Avoid excessive remote resize requests during interactive keyboard animation; debounce changes.
7. GNOMAD branding must never overwrite remote content or inject GNOMAD themes into Ubuntu.

10.3 Input modes

Default: Direct Touch. A tap at visual coordinate (x,y) targets the corresponding remote UI location, rather than moving an on-screen cursor via a trackpad gesture. Preserve existing implementation semantics. Distinguish tap, long-press, scroll, drag, and multi-touch according to actual protocol capabilities; where touch injection is unavailable, use a documented pointer-event approximation without claiming native multitouch.

Optional: Precision. Provide an explicit alternate input mode for tiny targets, hover, or fine control. Clearly indicate selected mode in Node controls. Avoid silent automatic mode changes. Native iOS keyboard toggles through the Node; text entry must remain functional.

10.4 Node placement

• Default position: bottom-right, center at least 32pt from right usable edge and 38pt from bottom usable edge, adjusted for its actual radius and any obstruction.
• Collapsed visual diameter: 54pt; interactive area at least 54pt.
• Outer circle: deep plum at 92–96% opacity, subtle lavender border, dark shadow, optional narrow tangerine progress/active rim.
• Inside: simplified GNOMAD hood mark about 28–32pt tall.
• Node is draggable by touch and snaps to the nearest permitted left/right edge after release. Keep at least 8pt clearance from safe bounds and critical system gestures.
• Persist normalized position per orientation/device size; clamp to visible bounds after rotation or layout change.
• Tapping toggles expanded state. Dragging does not accidentally activate the menu.
• While collapsed, do not show a persistent text label.

────────

11. Screen 5: Expanded GNOMAD Node

Reference: fifth phone. A dark, floating compact menu anchored near the Node, with six stacked controls and a close affordance. The background is the actual live remote desktop dimmed only if needed to distinguish the menu. Never replace the live remote frame with a branded background.

11.1 Panel appearance

• Width: min(264pt, usableWidth − 32pt).
• Height: content-driven, normally 300–370pt, never exceed usableHeight − 24pt; scroll internally if necessary.
• Background: #241B31 at 97% opacity; 20pt radius; 1pt lavender border at 40% opacity.
• Shadow: 0 12px 30px rgba(0,0,0,.5).
• Inner padding: 8pt top/bottom, 10pt horizontal.
• Each menu row: minimum 48pt high; leading 30–34pt icon tile; text stack; optional chevron for submenus.
• Separators: 1pt lavender at 18% opacity, inset to content edges.
• Close affordance: 44pt target with x icon; can be positioned just above panel or in top-right panel corner, but must not overlap rows.
• Panel anchors near Node and flips upward/leftward as needed to stay within viewport. Expanded state should preserve Node’s position as much as practical.

11.2 Controls in exact order

|Order|Label       |Secondary label                          |Required action                                                                                                                                     |
|----:|------------|-----------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------|
|1    |`Desktop`   |`Overview & windows`                     |Invoke existing remote desktop overview/window command if supported; otherwise expose a clearly labeled available desktop action rather than a no-op|
|2    |`Keyboard`  |`Show iOS keyboard` / `Hide iOS keyboard`|Toggle native keyboard and sync state                                                                                                               |
|3    |`Input Mode`|`Touch (Direct)` or `Precision`          |Open mode picker; preserve selected mode                                                                                                            |
|4    |`Display`   |`Resolution & scaling`                   |Open display controls with fit/fill/1:1 and supported remote-resize options                                                                         |
|5    |`Session`   |`Connection info`                        |Open session metadata/latency/details without exposing secrets                                                                                      |
|6    |`Disconnect`|none                                     |Present disconnect confirmation or perform the existing safe disconnect flow                                                                        |

Disconnect text/icon uses tangerine or rose, never an ambiguous success green. Unsupported features must be clearly disabled or omitted with a documented rationale, not clickable dead ends.

11.3 Dismissal

Tap outside, tap Node again, swipe down if appropriate, press close, or trigger accessibility escape. Dismissal must restore direct desktop input immediately. When panel is open, touches inside it must never pass through to the remote session. Dimming must not persist after close.

────────

12. Additional root screens

12.1 Activity

Use same header, background, tab bar, typography, and card treatment as Machines. Show real local/session event history where available: machine label, timestamp, outcome, and optionally duration. Use No recent sessions yet. with a small idle mascot if empty. No fabricated usage charts or analytics. Allow clearing history only with explicit confirmation and according to existing privacy model.

12.2 Setup

Use grouped plum cards with 20pt radius and 12–16pt inner spacing. Suggested groups: Connections (add host, pairing, saved machine management), Viewer (input default, scaling, Node position reset), Appearance (Reduce Motion preference, if not solely system-controlled), Help & Diagnostics, About GNOMAD. Display current app version and acronym expansion. Do not request permissions until needed. Never display saved passwords in plaintext.

12.3 Machine details / add machine

Preserve existing connection data model and validation. Apply the same typography, color tokens, field radii (12pt), focus ring (tangerine), and grouped layout. Fields use visible labels, error messages, and secure text entry for credentials. Keep existing authentication, pairing, and connection types intact. Do not delete advanced options to make the UI prettier.

────────

13. Status illustrations and exact copy

The reference board contains six lower vignettes. Implement as reusable StatusIllustration states, not six hard-coded screens.

|State         |Illustration                                               |Heading                                 |Supporting text                                          |
|--------------|-----------------------------------------------------------|----------------------------------------|---------------------------------------------------------|
|`empty`       |Sad/neutral mascot beside outlined empty desktop frame     |`Your desk is looking a little empty.`  |`Add a machine to take your desktop somewhere else.`     |
|`searching`   |Walking mascot with magnifying glass accent (prop optional)|`Locating machine...`                   |`Searching for your saved machine.`                      |
|`found`       |Happy mascot beside small machine tile                     |`<HOST> found.`                         |`Establishing a connection.`                             |
|`adapting`    |Mascot beside a portrait frame                             |`Adapting desktop...`                   |`Preparing your screen and input.`                       |
|`success`     |Mascot stepping aside from bright portrait doorway         |`You're not at your desk.`              |`Welcome back.`                                          |
|`disconnected`|Sleepy/sad mascot beside unplugged cable glyph             |`Looks like your desktop stayed behind.`|`Reconnecting...` only when retry is actively in progress|

When no automatic retry is running, replace Reconnecting... with a specific error and a Reconnect button. In all user-facing dynamic copy, replace <HOST> with the actual machine display name, sanitized and length-limited. The mascot can be hidden on narrow/keyboard-heavy screens to protect usability.

────────

14. Motion and interaction language: Adaptive Geometry

14.1 Principles

• Shape transformations represent actual movement between connection states, not decorative noise.
• Landscape → portrait morph communicates remote desktop adaptation.
• Mascot movement communicates status; no looping movement during normal work.
• The GNOMAD Node opens with a subtle expansion, never a full-screen takeover.
• Keep animation fluid but prioritize actual session latency and responsiveness.

14.2 Timing tokens

|Token            |Duration |Curve                |Use                             |
|-----------------|--------:|---------------------|--------------------------------|
|`motion.fast`    |120ms    |ease-out             |Press feedback, icon tint       |
|`motion.standard`|220ms    |ease-in-out          |Card transitions, menu show/hide|
|`motion.expand`  |280ms    |spring, low overshoot|Node expansion                  |
|`motion.scene`   |450ms    |ease-in-out          |Desktop frame morph             |
|`motion.status`  |600–900ms|ease-in-out          |One-time mascot gestures        |

Do not run animations merely to fill a time quota. Respect iOS Reduce Motion: replace large translations, rotations, and morphs with fades of ≤150ms; stop continuous mascot loops. Avoid blinking text or rapidly flashing status indicators.

14.3 Haptics

Light selection feedback on successful machine selection and input mode change, medium feedback on successful connection only if user preference/system policy permits, warning haptic on disconnect/error. No repeated haptics during retries or progress updates.

────────

15. Accessibility, privacy, and robustness

• VoiceOver labels for mascot (GNOMAD mascot, decorative where appropriate), machine cards, statuses, Node, menu rows, and close button. Avoid reading redundant illustration descriptions.
• All interactive controls ≥44pt target; visible focus indication for external keyboard/switch control.
• Dynamic Type and larger text must reflow cards and menus; do not clip Connect or Disconnect.
• Do not rely on orange/green/red alone for connection status.
• Reduce Motion and Increase Contrast must be respected. Prefer opaque panel backgrounds when Reduce Transparency is enabled.
• Respect system appearance preference where feasible, but the canonical GNOMAD brand is dark. If adding light mode, design it separately; do not automatically invert colors.
• Keep hostnames, addresses, credentials, tokens, and session contents out of analytics and screenshots unless explicitly authorized.
• If live machine thumbnails are implemented, treat them as potentially sensitive; never upload them to a third-party service for decoration.
• Backgrounding/foregrounding must not lose Node state or break the remote session lifecycle.
• Disconnect and retry paths must cleanly release resources and prevent duplicate sessions.
• Show actual error details in a user-comprehensible way; preserve access to technical diagnostics separately.

────────

16. Implementation architecture and assets

16.1 Suggested component boundaries (adapt names to codebase)

```text
Brand/
  GNOMADColors
  GNOMADTypography
  GNOMADSpacing
  GNOMADMascot
  GNOMADLogo
  GNOMADIcons
Components/
  MachineCard
  ConnectionStatusBadge
  GNOMADPrimaryButton
  GNOMADTabBar
  ConnectionTimeline
  StatusIllustration
  GNOMADNode
  GNOMADNodeMenu
  ViewerDisplayControls
Screens/
  MachinesScreen
  ActivityScreen
  SetupScreen
  AddMachineScreen
  MachineDetailsScreen
  ConnectingScreen
  AdaptingScreen
  RemoteViewerScreen
State/
  ConnectionState
  MachineAvailabilityState
  ViewerInputMode
  ViewerGeometry
  NodePosition
```

These are logical boundaries, not a mandate to rewrite existing app architecture. Integrate into the existing framework and routing system.

16.2 Required deliverables

1. Editable vector mascot master and expression variants.
2. Primary full/compact/monochrome logo variants.
3. 1024px iOS icon source and asset-catalog output.
4. Shared color, typography, spacing, radius, motion tokens.
5. Machines, Activity, Setup, connecting, adapting, viewer, and Node UI implementations.
6. Proper safe-area-aware viewport and Node positioning integration.
7. Screenshot fixtures or previews for each screen and connection/error state.
8. Automated tests for critical transitions, hit targets, state binding, and geometry.
9. Implementation notes listing any unavoidable deviations from the concept sheet.

16.3 File naming convention for design assets

```text
assets/gnomad/
  mascot-master.svg
  mascot-default.svg
  mascot-walking.svg
  mascot-happy.svg
  mascot-curious.svg
  mascot-sleepy.svg
  mascot-sad.svg
  symbol-hood.svg
  logo-full.svg
  logo-compact.svg
  logo-monochrome.svg
  app-icon-1024.png
```

SVG is the preferred editable master; render to platform-supported vector/PDF/image assets as needed. Do not bundle the large brand concept collage as the production UI.

────────

17. Screen-by-screen QA and acceptance criteria

17.1 Visual review

☐ Brand background and card surfaces match specified color tokens.
☐ Orange is reserved for primary actions/active progress, not every decorative element.
☐ Mascot hood is gradient, face black with white >_, feet detached; no literal garden gnome.
☐ Full wordmark and app icon share the same hood silhouette.
☐ Geist and IBM Plex Mono are applied to their defined roles.
☐ Machines layout visually resembles first reference phone: compact header, heading, machine cards, add-machine row, three-item bottom nav.
☐ Connecting layout resembles second reference phone: centered mascot, vertical truthful timeline, bottom Cancel.
☐ Adapting layout resembles third reference phone: landscape/portrait illustration, brief status, real or indeterminate progress.
☐ Viewer resembles fourth reference phone in chrome only: real desktop edge-to-edge in usable area, no GNOMAD tab bar, small bottom-right Node.
☐ Expanded Node resembles fifth reference phone: dark floating panel, ordered controls, anchored to Node, dismissible.
☐ Empty and error states use matching mascot family and approved copy.

17.2 Behavioral review

☐ Available machine card and Connect button start one connection request.
☐ Card settings affordance never accidentally connects.
☐ Offline/unknown availability is labeled honestly.
☐ Connecting timeline advances from real state events only.
☐ Cancel aborts transport and prevents delayed navigation into Viewer.
☐ Adapting does not impose fake delay or fake percentages.
☐ Successful connection reveals the first usable real remote frame.
☐ Direct-touch mapping selects the location tapped after resizing, zooming, and keyboard changes.
☐ Precision mode is explicit and switchable.
☐ Viewer does not cover remote content with the previously identified top obstruction.
☐ Viewer respects home-indicator exclusion and dynamic safe areas.
☐ Node drag does not trigger tap; Node stays visible after orientation/keyboard changes.
☐ Node menu controls are functional or honestly disabled.
☐ Taps on Node menu never leak through to remote desktop.
☐ Disconnect is safe and returns to Machines with correct state.
☐ Reconnect copy reflects whether retry is actually happening.
☐ VoiceOver, Dynamic Type, Reduce Motion, and external keyboard navigation work.

17.3 Minimum device and state matrix

Test on: iPhone 14 portrait (priority reference), one smaller supported iPhone, one larger iPhone, and landscape if supported. Test with 0/1/many saved machines; available/offline/unknown machine; first-time pairing; slow connection; auth failure; timeout; user cancellation; successful connection; remote resize unsupported; keyboard open/closed; Node near each screen edge; session disconnect; automatic retry; app background/foreground; large text; Reduce Motion; VoiceOver.

────────

18. Recommended implementation order

Phase 1: Audit and preservation. Identify current navigation, RDP session lifecycle, machine storage, touch mapping, viewer resize, top obstruction, floating control, and existing settings. Record what already works before changing it.

Phase 2: Tokens and assets. Add palette, fonts, mascot vectors, logo, app icon, icon set, and reusable card/button components. Verify contrast and small-size icon readability.

Phase 3: Dashboard. Rebrand Machines, Activity, Setup, add/edit machine flows. Connect existing real data and actions. Verify one-tap connect and status correctness.

Phase 4: Connection experience. Implement truthful timeline and adapting transition; wire cancel/error/retry without fake progress.

Phase 5: Viewer. Preserve remote rendering and direct-touch behavior; fix actual safe-area sizing and geometry; add Node visual and expanded menu; test on iPhone 14.

Phase 6: QA and polish. Accessibility, motion preferences, device matrix, screenshots, asset consistency, regression tests, and documentation.

Do not merge a purely visual redesign that breaks remote input, connectivity, or existing host settings.

────────

19. Explicit exclusions / future considerations

Not in this redesign: Ubuntu theme replacement, a custom GNOME Shell, a GNOMAD-branded desktop wallpaper injected into remote machines, forced desktop-side companion installation, new network protocol, new authentication model, artificial live machine screenshots, speculative analytics, or an unrelated new feature set. Future Android support and richer desktop integration may be considered separately, but must not drive iOS v1 scope creep.

Reference interpretation notes: The concept board’s illustrated phone displays and tiny text are stylized, not precise system screenshots. The board shows some decorative progress, placeholder host names, and illustrated Ubuntu screens. This specification requires real state, real remote content, and dynamic host data. The goal is to reproduce the design identity and interaction composition, not copy decorative inaccuracies into functional software.

────────

20. Final implementation brief for an AI coding agent

> Rebrand the existing iOS remote desktop application as **GNOMAD (GNOMAD’s Not On My Actual Desk)** according to `gnomad-redesign-spec.md` and the supplied GNOMAD visual concept sheet. Implement the **Living Terminal** mascot, GNOMAD OS aubergine/tangerine palette, Geist + IBM Plex Mono typography, mobile-native Machines dashboard, truthful connection timeline, Adaptive Geometry transition, edge-to-edge safe-area-aware remote viewer, and draggable expandable GNOMAD Node. Reuse existing application architecture and preserve all working RDP, machine configuration, direct-touch input, authentication, session management, and display adaptation features. Do not theme the remote Ubuntu desktop. Build actual functional controls, not static mockups. Validate against the acceptance criteria, capture screenshots for review, and report any deviations or unsupported functions explicitly.

Definition of done: The app visually follows the reference board, behaves according to this document, remains a functional remote desktop client, and passes the device/state/accessibility matrix without regressing existing capabilities.
