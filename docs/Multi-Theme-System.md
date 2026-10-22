GNOMAD: Multi-Theme System Implementation

Objective

Implement a comprehensive, persistent, application-wide theme system for GNOMAD.

Replace the existing Ubuntu-inspired color scheme with GNOMAD Field Notes as the new default visual theme.

Preserve the existing Ubuntu-inspired palette as a selectable legacy theme, alongside five additional themes.

The application must support six themes:

1. Field Notes (new default)
2. Ubuntu Classic (original GNOMAD appearance)
3. Evergreen
4. Afterhours
5. Ultraviolet
6. Signal

IMPORTANT: Preserve the existing GNOMAD logo and its original colors across every theme.

The logo’s orange-to-lavender gradient is an intentional tribute to GNOMAD’s Ubuntu origins and must remain unchanged.

This is a visual theming project, not an application redesign.

All existing functionality, navigation, window layouts, components, animations, and behaviors must be preserved unless modifications are necessary to support the theme system.

⸻

PHASE 1: REPOSITORY INSPECTION

Before making changes:

1. Inspect the entire GNOMAD project structure.
2. Identify the application’s UI framework and styling architecture.
3. Locate existing color definitions, theme utilities, and shared styling components.
4. Identify all hardcoded colors throughout the application.
5. Locate the GNOMAD logo and associated assets.
6. Identify existing settings persistence mechanisms.
7. Identify existing Settings screen components.
8. Inspect all screens, including:
    * Face ID lock screen
    * Machines
    * Machine cards
    * Connection interfaces
    * GNOMAD Host pairing
    * Activity
    * Settings
    * Remote desktop viewer
    * GNOMAD Node
    * Loading screens
    * Error states
    * Modal presentations
    * Alerts and dialogs
9. Identify native system components that may require special appearance handling.
10. Identify whether the project already supports light/dark appearance or custom themes.

Do not assume the project uses a particular framework.

Adapt the implementation to the existing architecture.

Before replacing existing colors, capture the current palette accurately from the source code.

Do not reconstruct the original palette from screenshots or approximations.

⸻

PHASE 2: PRESERVE THE ORIGINAL THEME

Theme ID: ubuntu-classic

Display name: Ubuntu Classic

Description:

“The original GNOMAD look. A little piece of Ubuntu, wherever you go.”

This theme must preserve the application’s existing appearance as closely as possible.

Requirements

* Extract existing colors from the current implementation.
* Preserve original background colors.
* Preserve original surface colors.
* Preserve existing gradients.
* Preserve original button colors.
* Preserve existing text colors.
* Preserve border treatments.
* Preserve existing terminal colors.
* Preserve existing connection indicators.
* Preserve original window control colors.

The Ubuntu Classic theme should visually match the application before this implementation.

If existing components use specialized colors not represented by the general theme tokens, preserve them using appropriate semantic or component-specific tokens.

Do not replace the existing colors with approximate values.

Store the extracted palette in the centralized theme system.

⸻

PHASE 3: DEFINE THE NEW COLOR PALETTES

Implement the following five additional themes.

THEME 1: FIELD NOTES

Theme ID: field-notes

Display name: Field Notes

Description:

“Built for the wandering desktop. Rugged, unconventional, and ready to roam.”

Status: DEFAULT THEME

Color Palette

Token	Name	Hex
background	Carbon	#171B1A
surface	Graphite	#252B28
surfaceElevated	Field Gray	#343B35
primary	Acid Lime	#C6F36B
secondary	Desert Sand	#D7BE94
textPrimary	Chalk	#F2F1E8
textSecondary	Stone	#A9AEA3
border	Iron	#454C43
error	Burnt Coral	#EE806E

Visual Direction

Field Notes should feel like a rugged digital field instrument.

The interface should combine:

* Dark charcoal surfaces
* Subtle earthy undertones
* Acid-lime interaction highlights
* Warm sand secondary accents
* High-contrast chalk typography
* Restrained borders
* Minimal decorative gradients

Avoid excessive neon effects.

Avoid making the interface resemble a gaming application.

The goal is a distinctive, approachable developer utility.

Component Application

Application background

Carbon #171B1A

Primary window surfaces

Graphite #252B28

Elevated cards and selected containers

Field Gray #343B35

Primary buttons

Acid Lime #C6F36B

Primary button text

Carbon #171B1A

Secondary buttons

Graphite or Field Gray with appropriate borders.

Selected navigation

Acid Lime.

Inactive navigation

Stone.

Window borders

Iron.

Terminal accents

Acid Lime for application-owned terminal UI elements.

Connection indicators

Use semantic status colors, not the primary accent indiscriminately.

GNOMAD mascot

Preserve the existing orange-to-lavender gradient.

Do not recolor it.

⸻

THEME 2: EVERGREEN

Theme ID: evergreen

Display name: Evergreen

Description:

“Fresh, independent, and a little closer to nature.”

Color Palette

Token	Hex
background	#101D1A
surface	#1B302A
surfaceElevated	#294239
primary	#83E8B5
secondary	#A8CBB7
textPrimary	#F3F5EB
textSecondary	#A3B8AC
border	#3B5449
error	#F17C78

Visual Direction

A forest-inspired developer interface.

Use deep green backgrounds, soft mint interaction highlights, and warm ivory typography.

The result should feel modern, approachable, and independent.

⸻

THEME 3: AFTERHOURS

Theme ID: afterhours

Display name: Afterhours

Description:

“Midnight computing, without the desk.”

Color Palette

Token	Hex
background	#101624
surface	#1D293C
surfaceElevated	#293950
primary	#9B9BFF
secondary	#69D9E8
textPrimary	#F5F7FF
textSecondary	#A3AEC4
border	#38465E
error	#F37D85

Visual Direction

A futuristic remote computing environment.

Use deep navy surfaces, electric periwinkle interactions, and cyan secondary highlights.

The interface should feel polished and sophisticated without becoming excessively futuristic.

⸻

THEME 4: ULTRAVIOLET

Theme ID: ultraviolet

Display name: Ultraviolet

Description:

“Creative computing, just beyond the visible.”

Color Palette

Token	Hex
background	#14121C
surface	#242032
surfaceElevated	#332C46
primary	#C29BFF
secondary	#78DDCE
textPrimary	#F6F2FA
textSecondary	#AFA6BF
border	#484057
error	#F18BA0

Visual Direction

An expressive, premium developer environment.

Use ink-black backgrounds, muted violet surfaces, orchid interaction colors, and soft teal secondary accents.

Avoid reproducing the Ubuntu Classic appearance.

⸻

THEME 5: SIGNAL

Theme ID: signal

Display name: Signal

Description:

“Stay connected. Stay in control.”

Color Palette

Token	Hex
background	#11151B
surface	#202831
surfaceElevated	#303C47
primary	#F5D76E
secondary	#88D8F2
textPrimary	#F4F7FA
textSecondary	#A5B2BE
border	#40505D
error	#F47D79

Visual Direction

A modern communications instrument.

Use graphite surfaces, signal-yellow interaction colors, and ice-blue connection accents.

The interface should feel industrial, precise, and dependable.

⸻

PHASE 4: CENTRALIZED THEME ARCHITECTURE

Create a centralized theme system appropriate for the application’s existing framework.

Do not scatter conditional theme checks throughout individual screens.

Use semantic design tokens.

Required Core Tokens

Every theme must define:

Backgrounds

* background
* surface
* surfaceElevated
* surfaceInset
* surfaceOverlay

Typography

* textPrimary
* textSecondary
* textMuted
* textInverse
* textDisabled

Interactions

* primary
* primaryPressed
* primaryDisabled
* secondary
* secondaryPressed
* focusRing
* selection

Borders

* border
* borderSubtle
* borderStrong

Status

* success
* warning
* error
* info
* disconnected
* connecting
* connected

Navigation

* navigationBackground
* navigationActive
* navigationInactive
* navigationIndicator

Window Components

* windowBackground
* windowHeader
* windowBorder
* windowControlBackground
* windowControlForeground
* windowControlActive

Terminal UI

* terminalBackground
* terminalForeground
* terminalPrompt
* terminalAccent
* terminalMuted

Overlays

* overlayBackground
* modalBackground
* modalBorder
* scrim

Additional semantic tokens may be introduced where needed.

Derived Tokens

The supplied palettes define the core visual identity.

Derive additional semantic colors systematically.

Do not choose arbitrary colors independently for each screen.

Derived colors should remain consistent with their parent palette.

Use accessible contrast ratios wherever practical.

Aim for:

* WCAG AA contrast for normal text.
* At least 3:1 contrast for meaningful graphical controls.
* Clearly distinguishable active, inactive, disabled, and error states.

Do not sacrifice readability merely to preserve a palette value.

Document any necessary accessibility adjustments.

⸻

PHASE 5: PROTECT GNOMAD BRAND ASSETS

The existing GNOMAD logo must remain unchanged.

This includes:

* Logo geometry
* Orange-to-lavender gradient
* Terminal symbol
* Internal dark shape
* Proportions
* Existing asset files
* App icon

Do not generate replacement logos.

Do not apply theme tinting to the logo.

Do not modify the logo’s gradient dynamically.

Do not replace the logo with monochrome variants.

Do not alter the logo to match the active theme.

This rule applies to:

* Lock screen
* Main navigation header
* Loading screens
* Pairing screens
* Onboarding
* Settings
* Splash screens
* Any other location displaying the logo

The GNOMAD logo is a permanent brand element, not a theme-dependent UI component.

The original gradient is an intentional reference to Ubuntu.

All six themes must use the same logo.

⸻

PHASE 6: THEME SELECTION INTERFACE

Add a dedicated theme selection section to GNOMAD Settings.

Location

Settings → Appearance

If an Appearance section does not exist, create one using the application’s established Settings layout.

Do not disrupt existing settings.

Section Title

Appearance

Setting Label

Color Theme

Supporting Text

“Make GNOMAD feel like yours.”

Theme Options

Display all six themes:

1. Field Notes
2. Ubuntu Classic
3. Evergreen
4. Afterhours
5. Ultraviolet
6. Signal

Theme Preview Cards

Each theme should have a visual preview.

Every preview must include:

* Theme name
* Short description
* Background color
* Surface color
* Primary accent
* Secondary accent
* Text color
* Selection indicator

Use a compact visual representation of the theme.

A miniature window preview is preferred.

For example, the preview may contain:

* A small window title bar
* A mock terminal prompt
* A miniature button
* A few representative color swatches

Do not require the user to open a theme to understand its appearance.

Selection Behavior

When a user selects a theme:

1. Update the application appearance immediately.
2. Apply the theme across the entire application.
3. Persist the selected theme.
4. Update the selection indicator.
5. Preserve the user’s current navigation state.
6. Do not require an application restart.

Theme changes should not interrupt an active remote desktop session.

Do not reconnect, disconnect, resize, or recreate remote sessions solely because the theme changes.

Selection Indicator

The selected theme must be clearly identified.

Use the theme’s primary accent for the selection indicator.

Do not rely exclusively on color to communicate selection.

Include a checkmark or equivalent accessible indicator.

⸻

PHASE 7: THEME PERSISTENCE

Theme selection must persist between launches.

Use the project’s existing preferences storage mechanism where possible.

Requirements:

* Store the selected theme using its stable theme ID.
* Restore the selected theme on application startup.
* Apply the stored theme before the main interface becomes visible whenever feasible.
* Avoid flashing the default theme before applying the saved theme.
* Handle missing preferences gracefully.
* Handle unknown or invalid theme IDs gracefully.
* Do not overwrite unrelated settings.

Default Behavior

For new installations:

field-notes

For existing installations upgrading from the original Ubuntu-inspired GNOMAD:

Preserve the user’s current appearance by initially selecting:

ubuntu-classic

This avoids unexpectedly changing the appearance for existing users.

However, Field Notes must be the default for new installations.

If the application does not have a reliable way to distinguish existing installations from new ones, investigate the existing settings or migration architecture and implement the safest reasonable migration strategy.

Do not invent unreliable installation-history detection.

Document the chosen migration behavior.

⸻

PHASE 8: APPLICATION-WIDE THEME INTEGRATION

Apply the theme system consistently throughout GNOMAD.

8.1 Lock Screen

Theme:

* Background
* Unlock button
* Text
* Supporting text
* Loading indicators

Preserve the original GNOMAD logo.

Face ID functionality must remain unchanged.

8.2 Machines Screen

Theme:

* Main background
* Machine cards
* Window containers
* Window headers
* Connect buttons
* Status indicators
* Machine thumbnails where application-owned
* Secondary labels
* Navigation bar

Preserve machine data and functionality.

8.3 GNOMAD Host Pairing

Theme:

* Instruction containers
* Code input
* Pairing button
* Links
* Modal background
* Disabled states
* Error messages

Do not change pairing behavior.

8.4 Activity Screen

Theme:

* Activity window
* Activity entries
* Command labels
* Timestamps
* Status indicators
* Window controls

Maintain the existing terminal-inspired appearance.

Do not recolor actual remote terminal content or user-configured terminal output.

Only theme GNOMAD-owned UI elements.

8.5 Settings Screen

Theme:

* Section containers
* Headers
* Text
* Segmented controls
* Toggles
* Icons
* Dividers
* Navigation

Preserve existing settings behavior.

8.6 Remote Desktop Viewer

Theme only GNOMAD-owned viewer controls, including:

* GNOMAD Node
* Floating controls
* Input mode selectors
* Viewer toolbars
* Connection overlays
* Loading states
* Error overlays

Do not recolor, tint, filter, or otherwise alter the actual remote desktop image.

The remote Ubuntu desktop must retain its authentic colors.

The theme system affects GNOMAD’s interface, not the remote machine’s rendered content.

8.7 Loading Screens

Apply theme colors to:

* Background
* Progress indicators
* Status text
* Cancel button

Preserve the original GNOMAD logo.

8.8 Native Components

Ensure appropriate theme integration for:

* Sheets
* Dialogs
* Alerts
* Text inputs
* Keyboard appearance where supported
* System status bar styling
* Navigation elements
* Safe-area backgrounds

Respect platform limitations.

Do not attempt to recolor protected system UI elements.

⸻

PHASE 9: TERMINAL COLOR HANDLING

GNOMAD contains terminal-inspired interface elements.

Distinguish between:

1. Application-owned terminal styling
2. Actual remote terminal output

Application-owned terminal styling should follow the active GNOMAD theme.

Actual remote terminal content must retain its original colors.

For example:

The GNOMAD Activity screen may use Field Notes lime accents.

However, an Ubuntu terminal viewed through RDP must not have its colors modified.

Similarly, preserve any user-configured terminal color schemes.

⸻

PHASE 10: THEME PREVIEW AND DOCUMENTATION

Create a theme reference document:

docs/THEMES.md

If the repository uses another documentation structure, follow its conventions.

Document:

* Theme architecture
* Theme IDs
* Display names
* Color palettes
* Semantic tokens
* Derived token rules
* Theme persistence
* Migration behavior
* Brand asset protection
* How to add additional themes
* How to modify an existing theme
* Accessibility considerations

Include a clear warning:

Do not recolor the GNOMAD logo when creating new themes.

Also document which components intentionally remain unaffected by application themes.

⸻

PHASE 11: TESTING AND VALIDATION

Implement appropriate automated tests using the project’s existing testing framework.

Theme Registry Tests

Verify:

* All six themes exist.
* All required tokens are defined.
* Theme IDs are unique.
* Theme values are valid.
* Field Notes is the default for new installations.

Persistence Tests

Verify:

* Theme selection persists.
* Saved themes restore correctly.
* Invalid theme IDs fall back safely.
* Existing installation migration behaves as intended.

UI Tests

Verify:

* Theme selection updates visible components.
* Settings selection reflects the active theme.
* Buttons remain readable.
* Disabled states remain distinguishable.
* Navigation remains legible.
* Modal backgrounds update.
* Loading screens use the correct theme.
* Lock screen functionality remains intact.

Brand Protection Tests

Verify:

* The GNOMAD logo is not dynamically tinted.
* Logo asset files remain unchanged.
* All themes display the same logo.

Regression Tests

Verify:

* RDP functionality remains unchanged.
* GNOMAD Host pairing remains unchanged.
* Face ID authentication remains unchanged.
* GNOMAD Node behavior remains unchanged.
* Touch and Precision input modes remain unchanged.
* Session persistence remains unchanged.
* Remote desktop rendering remains unchanged.
* Theme switching does not disconnect active sessions.

Visual Validation

Where supported by the project:

Capture screenshots of the Machines and Settings screens under all six themes.

Compare Ubuntu Classic against the original appearance.

Verify Field Notes against the provided color specifications.

Inspect for hardcoded colors that escaped migration.

⸻

PHASE 12: IMPLEMENTATION CONSTRAINTS

Follow these rules throughout implementation.

Preserve Functionality

Do not rewrite existing application functionality unnecessarily.

Preserve Layouts

Do not redesign screens.

Do not alter spacing, typography, or component geometry unless necessary for theme integration.

Preserve Brand Identity

Do not modify GNOMAD’s existing logo.

Avoid Duplication

Do not create six copies of individual components.

Components should consume semantic theme tokens.

Avoid Hardcoded Theme Conditions

Do not implement scattered logic such as:

if theme == "field-notes"

Instead, resolve the selected theme through the centralized theme provider or equivalent architecture.

Avoid Excessive Dependencies

Prefer existing project dependencies and native framework capabilities.

Maintain Performance

Theme switching should be lightweight and responsive.

Avoid unnecessary recreation of expensive remote desktop components.

Maintain Accessibility

Support readable text, visible focus states, and accessible theme selection.

Preserve User Data

Do not reset connections, paired machines, credentials, or application settings during theme migration.

⸻

PHASE 13: DELIVERABLES

After implementation, provide:

1. A summary of the theme architecture.
2. A list of files created.
3. A list of files modified.
4. The six registered themes.
5. Confirmation that Field Notes is the new-install default.
6. Confirmation that Ubuntu Classic preserves the original appearance.
7. Confirmation that the GNOMAD logo remains unchanged.
8. An explanation of theme persistence.
9. An explanation of existing-user migration behavior.
10. Test results.
11. Any remaining limitations or platform-specific constraints.

Do not claim a requirement is complete unless it has been implemented and verified.

If a requirement cannot be completed safely, explain why rather than silently omitting it.

⸻

ACCEPTANCE CRITERIA

Implementation is complete when:

* [ ]	Six themes are available.
* [ ]	Field Notes is the default for new installations.
* [ ]	Ubuntu Classic accurately preserves the original palette.
* [ ]	Evergreen is implemented.
* [ ]	Afterhours is implemented.
* [ ]	Ultraviolet is implemented.
* [ ]	Signal is implemented.
* [ ]	Users can switch themes in Settings.
* [ ]	Theme changes apply immediately.
* [ ]	Theme preferences persist between launches.
* [ ]	Existing users retain their original appearance during migration where reliably identifiable.
* [ ]	All GNOMAD-owned screens respect the active theme.
* [ ]	Actual remote desktop content remains unaffected.
* [ ]	GNOMAD’s original logo and gradient remain unchanged.
* [ ]	Existing application functionality is preserved.
* [ ]	Automated tests pass.
* [ ]	Theme documentation is complete.

Final Instruction

Begin by inspecting the repository and identifying the existing styling architecture.

Implement the theme system in a way that is native to the existing GNOMAD codebase.

Prioritize maintainability, consistency, accessibility, and preservation of existing functionality.

The intended result is GNOMAD Field Notes as the new visual identity, with five alternative themes available to users and the original Ubuntu-inspired logo preserved as a permanent part of GNOMAD’s heritage.
