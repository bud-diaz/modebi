# GNOMAD Theme System

Implements `docs/Multi-Theme-System.md`. This document is the lasting
reference for the architecture that implementation plan produced; read it
before adding, removing, or modifying a theme.

## Architecture

All theme code lives in `apps/ios/ModebiUI/Sources/ModebiUI/DesignSystem/`:

- **`GnomadTheme.swift`** -- `GnomadThemeID` (the stable, persisted string
  ID per theme) and `GnomadTheme` (the full semantic token struct: every
  color + the two themed gradients a screen can use). The six registered
  themes are static members of `GnomadTheme` (`.fieldNotes`,
  `.ubuntuClassic`, `.evergreen`, `.afterhours`, `.ultraviolet`, `.signal`),
  collected in `GnomadTheme.all`.
- **`GnomadThemeStore.swift`** -- `@Observable @MainActor` class owning the
  active theme. `GnomadThemeStore.shared` is the single live instance the
  whole app uses; it's injected into the environment at the app root
  (`apps/ios/Modebi/App/ModebiApp.swift`,
  `apps/ios/ModebiLinuxApp/Sources/ModebiLinuxApp/ModebiApp.swift`) so new UI
  can read/mutate it the idiomatic SwiftUI way (`@Environment(GnomadThemeStore.self)`).
- **`GnomadPalette.swift`** -- the pre-existing color namespace (`GnomadPalette.primary`,
  `.textSecondary`, `.bg`, etc.) that ~20 feature files already reference
  throughout the app. Every member is now a **computed property** that
  forwards to `GnomadThemeStore.shared.current`, instead of a fixed
  literal. This was the key architectural decision: it means every
  existing call site repaints on a theme change automatically, with zero
  per-file edits and no scattered `if theme == "field-notes"` conditionals
  anywhere in the app (this was an explicit constraint in the spec). Swift's
  Observation runtime tracks the property read through this indirection
  exactly like a direct `@Observable` access, so `View.body` still
  re-invalidates correctly.
- New code that needs a token with no legacy `GnomadPalette` name (e.g.
  `windowHeader`, `navigationActive`, `focusRing`) should read
  `GnomadThemeStore.shared.current.<token>` or
  `@Environment(GnomadThemeStore.self) var themeStore; themeStore.current.<token>`
  directly, rather than inventing a new `GnomadPalette` alias.

## Theme IDs and display names

| ID (persisted) | Display name | Description |
|---|---|---|
| `field-notes` | Field Notes | "Built for the wandering desktop. Rugged, unconventional, and ready to roam." |
| `ubuntu-classic` | Ubuntu Classic | "The original GNOMAD look. A little piece of Ubuntu, wherever you go." |
| `evergreen` | Evergreen | "Fresh, independent, and a little closer to nature." |
| `afterhours` | Afterhours | "Midnight computing, without the desk." |
| `ultraviolet` | Ultraviolet | "Creative computing, just beyond the visible." |
| `signal` | Signal | "Stay connected. Stay in control." |

`field-notes` is the default for new installations. See "Persistence and
migration" below.

## Color palettes (the nine core tokens each theme's spec entry supplies)

| Token | Field Notes | Evergreen | Afterhours | Ultraviolet | Signal |
|---|---|---|---|---|---|
| background | `#171B1A` | `#101D1A` | `#101624` | `#14121C` | `#11151B` |
| surface | `#252B28` | `#1B302A` | `#1D293C` | `#242032` | `#202831` |
| surfaceElevated | `#343B35` | `#294239` | `#293950` | `#332C46` | `#303C47` |
| primary | `#C6F36B` | `#83E8B5` | `#9B9BFF` | `#C29BFF` | `#F5D76E` |
| secondary | `#D7BE94` | `#A8CBB7` | `#69D9E8` | `#78DDCE` | `#88D8F2` |
| textPrimary | `#F2F1E8` | `#F3F5EB` | `#F5F7FF` | `#F6F2FA` | `#F4F7FA` |
| textSecondary | `#A9AEA3` | `#A3B8AC` | `#A3AEC4` | `#AFA6BF` | `#A5B2BE` |
| border | `#454C43` | `#3B5449` | `#38465E` | `#484057` | `#40505D` |
| error | `#EE806E` | `#F17C78` | `#F37D85` | `#F18BA0` | `#F47D79` |

Ubuntu Classic's equivalents are the exact values extracted from the
pre-theme-system `GnomadPalette` (`background` `#211A2E`, `surface`
`#342A43`, `surfaceElevated` `#40334F`, `primary` `#FF9A55`, `secondary`
`#B6A3E3`, `textPrimary` `#FFF8EF`, `textSecondary` `#C8BDD8`, `border`
`#675477`, `error` `#F08B96`) -- see `GnomadTheme.ubuntuClassic` for every
other hand-preserved value (`surfaceInset`/`#191322`, `borderStrong`/`#9576AC`,
`success`/`#A6DFA3`, `black`/`#100D16`, `navigationBackground`/`#241B31`,
`terminalBackground`/`#2C001E`, the exact background/button gradients, and
the scrim's original `rgb(12,8,20) @ 66%`).

## Semantic tokens

Every `GnomadTheme` provides the full set the spec requires: backgrounds
(`background`, `surface`, `surfaceElevated`, `surfaceInset`,
`surfaceOverlay`), typography (`textPrimary`, `textSecondary`, `textMuted`,
`textInverse`, `textDisabled`), interactions (`primary`, `primaryPressed`,
`primaryDisabled`, `secondary`, `secondaryPressed`, `focusRing`,
`selection`, `onPrimary`), borders (`border`, `borderSubtle`,
`borderStrong`), status (`success`, `warning`, `error`, `info`,
`disconnected`, `connecting`, `connected`), navigation
(`navigationBackground`, `navigationActive`, `navigationInactive`,
`navigationIndicator`), window chrome (`windowBackground`, `windowHeader`,
`windowBorder`, `windowControlBackground`, `windowControlForeground`,
`windowControlActive`), terminal UI (`terminalBackground`,
`terminalForeground`, `terminalPrompt`, `terminalAccent`, `terminalMuted`),
overlays (`overlayBackground`, `modalBackground`, `modalBorder`, `scrim`),
plus `black` (darkest neutral) and the two themed gradients
(`backgroundGradient`, `primaryButtonGradient`).

## Derivation rules

The spec deliberately only hands each new theme nine core values and asks
for the rest to be derived "systematically... not arbitrarily per screen."
`GnomadTheme.derived(...)` is that single formula, used for Field Notes,
Evergreen, Afterhours, Ultraviolet, and Signal:

- `surfaceInset` = `background` darkened 18% toward black.
- `surfaceOverlay` = `surfaceElevated` mixed 20% toward `border`.
- `textMuted` = `textSecondary` at 75% opacity. `textDisabled` = `textSecondary` at 40%.
- `textInverse` / `onPrimary` = `background` (every theme's `primary` is a
  light/bright accent on a dark UI, so the dark `background` always reads
  as a legible label on top of it -- this is the direct descendant of the
  original spec's "never white on orange" rule, generalized to "never a
  light label on a light accent").
- `primaryPressed` / `secondaryPressed` = darkened 16% toward black.
  `primaryDisabled` = 35% opacity. `focusRing` = `primary` unchanged.
  `selection` = `primary` at 18% opacity.
- `borderSubtle` = `border` at 40% opacity. `borderStrong` = `border` mixed
  30% toward `textPrimary`.
- `success`/`warning`/`info` are **hue-preserving tints of `primary`**:
  same saturation/brightness as the theme's own accent, hue swapped to a
  fixed anchor (success 142°, warning 42°, info 206°). This is what keeps
  status colors feeling native to each theme's vibrancy instead of reusing
  one hand-picked green/amber/blue across all six themes. `disconnected` =
  `error`, `connecting` = `warning`, `connected` = `success`.
- Navigation/window/terminal tokens are aliases onto the above (e.g.
  `windowHeader` = `surfaceInset`, `navigationBackground` = `surface`,
  `terminalBackground` = `surfaceInset`) -- see the `derived` function body
  for the exhaustive mapping.
- `scrim` = `background` darkened 30%, at 66% opacity. `black` = `background`
  darkened 55%.
- `backgroundGradient` is a 3-stop vertical-ish gradient from `background`
  through two progressively darker steps (12%/22%). `primaryButtonGradient`
  is a 3-stop gradient from a lightened `primary` (12%) through `primary`
  to a slightly darkened `primary` (8%) -- the same shape as the original
  Ubuntu Classic button gradient, generalized.

All three primitives (`gnomadMixed`, `gnomadDarkened`/`gnomadLightened`,
`gnomadHuePreservingTint`) live as `Color` extensions at the bottom of
`GnomadTheme.swift`.

**Ubuntu Classic does not use this formula.** Per spec Phase 2 ("do not
replace the existing colors with approximate values"), every token that
already had a concrete value in the pre-theme `GnomadPalette` is hand-set
to that exact value. Only the handful of genuinely new tokens with no
legacy equivalent (`surfaceOverlay`, `textDisabled`, the `*Pressed`/`*Disabled`
states, `selection`, `borderSubtle`, `terminalMuted`, `overlayBackground`,
`warning`, `info`, `connecting`) use the same derivation formulas as the
other five themes, since there's nothing authentic to preserve for a token
that didn't exist before.

### Accessibility adjustments

No contrast-driven value substitutions were needed: every theme's
`textPrimary`/`textSecondary` are near-white against a near-black
`background`/`surface` (comfortably >7:1), and every `primary`/`secondary`
accent is bright enough against the dark surfaces to clear 3:1 for
graphical controls. `onPrimary`/`textInverse` deliberately resolve to the
theme's dark `background` rather than white, which is what keeps primary-button
label contrast correct across all six themes (a light accent with a dark
label, never the reverse). If a future theme's accent is darker or more
desaturated than these six, re-check `onPrimary` by hand -- the "always
background" rule only holds because every current `primary` is light.

## Persistence and migration

`GnomadThemeStore` persists the selected theme's **ID** (the stable raw
value, e.g. `"field-notes"`, not the display name) to
`UserDefaults.standard` under `modebi.selectedThemeID`, read back on
`GnomadThemeStore.init()`. `GnomadThemeStore.shared` is read eagerly inside
each `@main` App struct's `@State` (not lazily, only on first `RootView`
render) so the saved theme is already resolved before `WindowGroup`
composes its first frame -- no default-theme flash. An unrecognized/invalid
stored ID falls through the same path as "no stored ID at all," below.

**New installations** default to Field Notes (`GnomadThemeStore
.defaultThemeIDForFreshLaunch`). **Existing installations upgrading from
before the theme system existed** default to Ubuntu Classic instead, so
their appearance doesn't change out from under them.

There is no reliable "first launch ever" flag anywhere in this codebase to
branch on directly (the spec explicitly forbids inventing one), so
"existing install" is detected by checking whether *any* preference key a
pre-theme-system build could only have written by actually being used is
already present in `UserDefaults`:

- `systems.paperweight.modebi.hostProfiles.v2` (`HostProfileStore`, written
  the moment a user adds their first machine)
- `gnomad.sessionHistory.v1` (`SessionHistoryStore`, written after the
  first completed/attempted RDP session)
- `modebi.inputMode` (`ModebiAppState`, written if the user ever changed
  the Viewer input mode)
- `gnomad.requireDeviceAuthentication` (`GnomadPrivacyController`, written
  if the user ever toggled App Lock)

If any one of these exists, the install predates this theme system and the
default is Ubuntu Classic. If none exist, it's a genuinely fresh install
(nothing has ever written to GNOMAD's preferences) and the default is Field
Notes. Selecting a theme in Settings always overwrites only the
`modebi.selectedThemeID` key -- no other preference is touched.

## Brand asset protection

The GNOMAD logo/mascot and its orange-to-lavender hood gradient are
**never** themed. `GnomadPalette.hoodGradient` is a fixed `LinearGradient`
literal, not derived from `GnomadThemeStore` -- it renders identically
regardless of the active theme. `GnomadMascot.swift`'s own hex literals for
the hood (`#FFD09A`/`#FF9A55`/`#EF8269`/`#B6A3E3`) are likewise fixed and
must never be migrated onto `GnomadTheme` tokens or a per-theme switch.

**Do not recolor the GNOMAD logo when creating a new theme.** If you add a
seventh theme, do not touch `hoodGradient` or `GnomadMascot.swift` -- the
same logo renders in every theme, full stop.

## Unthemed surfaces

Two things are deliberately outside this theme system:

1. **The actual remote/RDP desktop content.** The theme system styles
   GNOMAD's own interface; it never recolors, tints, or filters the pixels
   of the remote Ubuntu desktop a session is displaying. Nothing in the
   FreeRDP rendering path reads from `GnomadThemeStore`.
2. **The native in-session Node/viewer overlay**
   (`ModebiFreeRDPDiagnosticSessionViewController.m`, mirrored byte-for-byte
   between the Xcode and Linux-cross targets). It mirrors the Ubuntu
   Classic palette as its own `ModebiGnomad*Color()` UIKit helpers and
   renders with those fixed values **regardless of the app's active
   SwiftUI theme**. This native view controller is handed control for the
   duration of an RDP session and sits entirely outside the SwiftUI view
   hierarchy the theme system threads through -- wiring it up would mean
   passing the selected theme's hex values across a session-launch
   boundary into Objective-C and keeping two mirrored `.m` files in sync
   under an existing test that enforces byte-identical mirroring. That's a
   real, known limitation of this implementation, not an oversight: the
   in-session floating controls will always render in Ubuntu Classic
   colors no matter which of the six themes is active elsewhere in the
   app. If this is worth fixing later, thread the active theme's hex
   values into `FreeRDPAdapter`'s session-launch call and replace the
   `.m` file's helpers with ones that read from it.

## How to add a new theme

1. Pick nine core values (`background`, `surface`, `surfaceElevated`,
   `primary`, `secondary`, `textPrimary`, `textSecondary`, `border`,
   `error`) and a `GnomadThemeID` raw value (kebab-case, stable forever
   once shipped -- it's what's persisted to disk).
2. Add a `public static let yourTheme: GnomadTheme = .derived(id: ..., ...)`
   block to `GnomadTheme.swift`, following the existing five.
3. Add it to `GnomadTheme.all` in the position you want it to appear in
   Settings.
4. Add a row to the palette table above in this document.
5. Do not touch `hoodGradient` or `GnomadMascot.swift`.
6. Add a `GnomadThemeTests` case asserting the new theme is present, has a
   unique ID, and that `GnomadTheme.theme(for:)` resolves it.

## How to modify an existing theme

Edit the theme's core-value arguments (for the five derived themes) or its
literal fields (for `ubuntuClassic`) directly in `GnomadTheme.swift`. Do not
add a new per-screen override -- if a screen looks wrong in a particular
theme, the fix belongs in that theme's token values or in the derivation
formula (if every theme shares the problem), never in a screen-local
conditional.
