GNOMAD: Redesign Concept

Product: GNOMAD
Recursive name: GNOMAD’s Not On My Actual Desk
Working tagline: The desktop isn’t a place.
Direction: Linux-inspired personality, native-mobile polish, and a desktop-first remote session.

1. Creative North Star

GNOMAD makes a remote Linux desktop usable from a phone without making the user feel trapped inside a traditional remote-desktop app. The app should feel like a lightweight mobile computing environment without pretending to be an operating system.

• Dashboard: polished, native-feeling, immediately useful.
• Remote viewer: immersive and nearly invisible as an app layer.
• Brand personality: clever, slightly absurd, rooted in GNU/Linux culture.
• Primary principle: the remote machine is the destination; GNOMAD gets out of the way.

Confirmed decisions

|Decision             |Direction                                                    |
|---------------------|-------------------------------------------------------------|
|App experience       |Native-feeling connection dashboard plus desktop-first viewer|
|Identity system      |Serious geometric primary mark plus playful secondary mascot |
|Color direction      |GNOMAD OS palette, inspired by Linux heritage                |
|Desktop-side branding|None for now; leave the Ubuntu environment visually unchanged|
|Mascot concept       |**B: The Living Terminal**                                   |
|Design language      |**Adaptive Geometry**                                        |
|Typeface pairing     |**Geist + IBM Plex Mono**                                    |
|Viewer controls      |Movable, collapsible **GNOMAD Node**                         |

2. Brand Identity: The Living Terminal

Concept

A tiny abstract character that looks like a living terminal prompt, not a literal garden gnome. It should feel at home in Linux desktop culture without copying GNOME branding or implying affiliation.

The hood is the body: a compact, rounded triangular or lowercase-g-suggestive silhouette. There are no arms in its default form. A dark inset face carries a simple >_ terminal expression, while two small detached geometric feet imply motion.

Construction guidelines

• Build from a few bold, vector-friendly shapes; avoid intricate outlines.
• Use a softly angular hood/body, with an asymmetrical lower curve that can subtly suggest g.
• Keep the face dark and legible; >_ should survive small sizes or simplify to a single glyph.
• Use two detached feet in lavender and/or tangerine.
• Make the silhouette recognizable without gradients, eyes, or feet.
• Avoid literal pointy hats, beards, garden-gnome references, or GNOME-project lookalikes.

Logo architecture

|Asset                     |Use                                                               |
|--------------------------|------------------------------------------------------------------|
|**Primary GNOMAD mark**   |App icon, compact navigation, GNOMAD Node                         |
|**GNOMAD wordmark**       |Welcome screen, website, marketing, documentation                 |
|**Living Terminal mascot**|Onboarding, loading, empty states, error and success illustrations|
|**Monochrome mark**       |Tiny controls, accessibility contexts, system-style surfaces      |

Recommended relationship: derive the primary mark from the mascot’s hood silhouette. The mascot is the full expression; the hood alone is the serious, scalable symbol. Do not place the full mascot on every screen.

Mascot states

• Idle/default: calm >_ expression.
• Walking/searching: detached feet shift; minimal motion trails.
• Curious: prompt tilts or changes subtly.
• Success: a small bounce or glow, then the mascot steps aside.
• Disconnected: sleepy or concerned face; never alarming or blameful.

Motion should respect reduced-motion settings. Create flat and monochrome variants alongside any gradient artwork.

3. GNOMAD OS Color System

The palette references Linux desktop heritage without reproducing Ubuntu’s identity.

|Role                 |Color            |Hex      |Intended use                                            |
|---------------------|-----------------|---------|--------------------------------------------------------|
|Background           |Deep Aubergine   |`#211A2E`|App canvas                                              |
|Surface              |Muted Plum       |`#342A43`|Machine cards, menus, panels                            |
|Primary              |Tangerine        |`#FF9A55`|Connect CTA, selected actions, focus moments            |
|Secondary            |Lavender         |`#B6A3E3`|Supporting highlights, illustrations, secondary controls|
|Text                 |Ivory            |`#FFF8EF`|Primary text                                            |
|Connected / Available|Terminal Green   |`#A6DFA3`|Positive connection status                              |
|Disconnected / Error |Disconnected Rose|`#F08B96`|Errors and unavailable states                           |

Usage rules

• Keep aubergine and plum dominant; use tangerine deliberately, not on every tappable element.
• Reserve green and rose primarily for semantic status, not decoration.
• Ensure text, buttons, and status badges meet accessible contrast requirements; adjust local shades where necessary.
• Test the identity in solid-color, grayscale, and small-icon variants, not only in glossy gradients.

4. Typography and Iconography

• Geist: primary interface type, headings, labels, buttons, and body text.
• IBM Plex Mono: hostnames, system details, technical labels, and connection-stage messaging.
• Icons: simple geometry, consistent stroke widths, legible at mobile sizes.
• Hierarchy: confident headings, short explanatory copy, restrained technical metadata.
• Voice: warm, clever, mildly irreverent. Humor belongs in supporting copy, not in urgent errors or destructive actions.

5. Adaptive Geometry

The interface visually expresses a desktop changing form to fit a mobile context.

• Cards: rounded rectangles with one subtle unconventional corner or geometric interruption.
• Transitions: landscape elements smoothly rearrange into portrait compositions.
• Loading: a desktop-shaped outline folds or reassembles into a phone-shaped viewport.
• Connection: the selected machine card expands toward the usable viewer area.
• Controls: compact shapes expand into purposeful panels, then collapse cleanly.
• Motion: fast and functional, never delaying a ready connection.

Keep these treatments subtle. A visual metaphor is useful only if it improves comprehension.

6. App Information Architecture

Primary areas

1. Machines: saved hosts and their availability, with one-tap connection.
2. Activity: recent sessions and relevant connection history, if supported.
3. Setup: pairing, connection preferences, input/display options, and help.

Avoid making secondary sections prerequisites for connecting. If activity tracking is not implemented, omit or defer that tab rather than shipping a placeholder.

Home: Your Machines

The home screen is a polished, native-feeling connection dashboard.

```text
┌─────────────────────────────┐
│ GNOMAD                  ⚙   │
│ Not On My Actual Desk       │
│                             │
│ YOUR MACHINES               │
│                             │
│ ┌─────────────────────────┐ │
│ │ PAL                 ●   │ │
│ │ Ubuntu 24.04            │ │
│ │ Available               │ │
│ │                         │ │
│ │       CONNECT →         │ │
│ └─────────────────────────┘ │
│                             │
│ + Add another machine       │
│                             │
│ Machines   Activity   Setup │
└─────────────────────────────┘
```

Machine card requirements

• Show a recognizable hostname, OS information when available, and a truthful connection state.
• Make the primary card action Connect; keep configuration in a distinct affordance.
• Distinguish Available, Connecting, Offline, and Unknown. Do not present an unverified host as available.
• Support multiple saved machines without clutter.
• Make adding a machine straightforward; optional desktop companion pairing must not become mandatory if manual RDP setup is supported.

Goal: one tap starts connecting to a configured machine.

7. Connection Experience

Proposed sequence

```text
LOCATING MACHINE...
PAL FOUND.
NEGOTIATING SESSION...
ADAPTING DESKTOP...
YOU'RE NOT AT YOUR DESK.
```

These labels are proposed UI copy, not a mandate to fabricate progress. Map each message to a real, observable stage. Skip stages that do not apply; do not hold the user on a branding animation after the session is ready.

Transition behavior

1. User taps Connect on a machine card.
2. The card expands into a focused connecting view.
3. GNOMAD displays actual connection status and a clear Cancel action.
4. A landscape desktop illustration adapts into a portrait viewport as an optional animation.
5. When the remote display is ready, the connecting UI disappears and the viewer takes over.

Provide a reduced-motion path and concise error recovery if connection fails.

8. Desktop Viewer: Get Out of the Way

Once connected, the remote desktop fills the usable viewport, not necessarily the phone’s physical full-screen rectangle.

• No persistent GNOMAD tab bar or bulky toolbar over the remote desktop.
• No decorative app branding inside the Ubuntu session.
• Respect the iPhone’s top obstruction, safe areas, and bottom home indicator.
• Preserve the earlier requirement to position the desktop below the unavoidable top overlay, rather than hiding desktop content behind it.
• Calculate remote display dimensions from the actual unobstructed viewer area; prefer resizing/reconfiguring the remote session over simply cropping a larger desktop.
• Support mobile-oriented, direct-touch interaction: taps should select targets like touch input, not merely move an indirect trackpad cursor.
• Offer a precision pointer mode when touch mapping is insufficient.

Implementation note: whether direct-touch semantics can be forwarded depends on the RDP client stack and remote desktop support. Validate the input capabilities instead of promising native multitouch everywhere.

9. GNOMAD Node: Floating Session Controls

The GNOMAD Node is the single persistent app-level control while connected.

Collapsed state

• Compact translucent circular or hood-shaped button featuring the primary GNOMAD mark.
• Draggable within the usable screen region; snaps to safe edges.
• Adjustable visibility/opacity if feasible.
• Remains reachable without covering essential system gesture areas.

Expanded state

A compact vertical or radial menu with clear labels and icons:

|Control   |Function                                           |
|----------|---------------------------------------------------|
|Desktop   |Remote desktop overview, if available              |
|Keyboard  |Toggle the iOS keyboard                            |
|Input Mode|Switch direct touch / precision pointer            |
|Display   |Resolution, scaling, and viewport preferences      |
|Session   |Connection details and status                      |
|Disconnect|End the remote session, with appropriate safeguards|

The Node should collapse automatically when the user returns to the desktop, but should not interfere with remote taps or gestures. Ensure touch targets are comfortably sized and the menu can be used with VoiceOver.

10. Voice, Messaging, and Mascot Placement

|Context         |Primary copy                              |Supporting copy / behavior                           |
|----------------|------------------------------------------|-----------------------------------------------------|
|No machines     |**Your desk is looking a little empty.**  |Add a machine to take your desktop somewhere else.   |
|Finding host    |**Locating machine…**                     |Mascot searches; show actual progress if available.  |
|Host found      |**PAL found.**                            |Establishing a secure connection.                    |
|Adapting        |**Adapting desktop…**                     |Optimizing for your screen, when applicable.         |
|Connected       |**You’re not at your desk.**              |Welcome back.                                        |
|Connection lost |**Looks like your desktop stayed behind.**|Reconnecting… only while an actual retry is underway.|
|Welcome / return|**Welcome back.**                         |Your desk missed you. Probably.                      |

Keep mascot appearances concentrated in onboarding, loading, and exceptional states. During an active session, the Node uses the simplified logo, not the full illustrated character.

11. Suggested Screen Set for Visual Exploration

1. Brand board: full mascot, hood-only primary mark, wordmark, icon variants, palette, and typography.
2. Machines dashboard: available and offline machines, add-machine affordance, and bottom navigation.
3. Connecting screen: real stage indicator, Cancel action, and mascot animation treatment.
4. Adaptive transition: desktop landscape frame becoming a portrait viewport.
5. Immersive remote viewer: unobstructed desktop with collapsed Node.
6. Expanded Node: practical session controls with safe-area handling.
7. Mascot state sheet: idle, walking, curious, success, disconnected, and empty state.

The latest concept-board artwork can serve as visual inspiration, not a pixel-perfect implementation specification. Verify all copy, labels, proportions, and contrast independently.

12. Guardrails and Scope

In scope for the rebrand

• App logo, wordmark, mascot, color and type systems.
• Connection dashboard and related states.
• Connection transitions and copy.
• GNOMAD Node appearance and interaction.
• Viewer framing and app-level safe-area behavior.

Out of scope for now

• GNOMAD-themed Ubuntu desktop, shell, icons, or wallpaper injection.
• Changes to the remote machine’s visual identity.
• A new desktop environment or operating system.
• Mandatory companion software or features unrelated to the core RDP workflow.

Non-negotiable UX principles

1. Connect quickly. Branding must not add friction.
2. Show truthful states. No fake connection progress or availability.
3. Protect screen real estate. The desktop takes priority.
4. Support direct touch where technically possible. Keep precision mode available.
5. Respect safe areas and accessibility. Do not crop essential remote content.
6. Keep personality optional and contextual. The mascot supports the product; it does not dominate it.

13. Recommended Implementation Order

1. Finalize the Living Terminal silhouette and hood-derived primary mark.
2. Validate logo readability at app-icon and Node sizes; produce flat/monochrome versions.
3. Implement design tokens for color, typography, radius, spacing, and motion.
4. Rebuild the Machines dashboard around one-tap connection.
5. Style connection, empty, failure, and recovery states using actual session data.
6. Implement the GNOMAD Node and safe-area-aware remote viewer.
7. Add restrained Adaptive Geometry transitions and mascot animation.
8. Audit accessibility, performance, touch mapping, and small-screen behavior.

────────

North star: GNOMAD should feel like a clever Linux-native spirit wrapped around a dependable mobile remote-desktop client. The mascot makes it memorable; the interface makes it useful; the viewer knows when to disappear.
