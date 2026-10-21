# GNOMAD redesign — implementation notes (spec v1.0)

Implements `docs/gnomad-redesign-spec.md` against the concept sheet
`docs/gnomad-redesign-mockup.PNG`. This file lists what was built, where it
lives, and every deliberate deviation (spec §16.2 item 9).

> **Build status:** written in a container with no Swift, Xcode or xtool
> toolchain and no iOS SDK. Nothing here has been compiled yet. Before
> merging, run `swift test --package-path apps/ios/ModebiCore`, then
> `scripts/linux-cross/assemble-modebi-app.sh` and `xtool install`, and walk
> the §17 checklist on an iPhone 14. What did run: `python3
> scripts/validate_structure.py`, `python3 -m pytest scripts/tests`, a
> byte-compare of the two native mirrors, and a bracket-balance check of the
> edited Objective-C.

## Where things live

| Spec area | Files |
|---|---|
| Tokens (§2–4, §14.2) | `ModebiUI/DesignSystem/` — `GnomadPalette`, `GnomadTypography` (+ `GnomadFonts`), `GnomadSpacing`, `GnomadRadius`, `GnomadMotion`, `GnomadCardBackground` |
| Fonts (§3) | `ModebiUI/Resources/Fonts/` — Geist Regular/Medium/SemiBold/Bold/Black and IBM Plex Mono Regular/Medium/SemiBold, with OFL licenses |
| Mascot, logo, icon (§5) | `ModebiUI/Branding/GnomadMascot.swift`, `GnomadMark.swift` (symbol + `GnomadLogo`); `assets/gnomad/*.svg`, `assets/gnomad/app-icon-1024.png`; generator `scripts/gnomad_brand_assets.py` |
| Components (§16.1) | `ModebiUI/Components/` — buttons, `ConnectionStatusBadge`, `GnomadTabBar`, `ConnectionTimeline`, `StatusIllustration`, header/eyebrow, form controls |
| Root IA (§6) | `App/RootView.swift`, `App/ModebiAppState.swift` (`ModebiTab` = `GnomadRootTab`) |
| Machines (§7) | `Features/Machines/` |
| Connecting / Adapting (§8–9) | `Features/Connection/` (`ConnectionFlow`, `ConnectingScreen`, `ConnectionStageCopy`) |
| Activity (§12.1) | `Features/Activity/ActivityScreen.swift`, `ModebiCore/Services/SessionHistoryStore.swift` |
| Setup (§12.2) | `Features/Setup/SetupScreen.swift` |
| Viewer Node (§10–11) | `ModebiFreeRDPDiagnosticSessionViewController.m` (both mirrors, byte-identical) |

The mascot geometry (128-unit master) is written three times: in the Python
generator, in SwiftUI, and in `UIBezierPath`. Change all three together.
Regenerate the assets with `python3 scripts/gnomad_brand_assets.py
--install-icon`.

## Truthful connection stages (§8.2)

| Timeline step | Real event behind it |
|---|---|
| LOCATING MACHINE… | `HostReachabilityProbe.probe` — a TCP connect to the saved host:port |
| `<HOST>` FOUND. | That probe positively succeeded. If the probe was inconclusive (`unknown`), the step is shown struck through as skipped and the attempt continues, as §7.3 asks. If the probe says `offline`, the attempt stops with a specific error and Retry. |
| ADAPTING DESKTOP… | `CompanionCoordinator.prepareDisplay(phone: true)`, the companion resizing the host display for this phone. The step appears only when phone display is on. |
| NEGOTIATING SESSION… | The RDP handshake. The native session view controller covers SwiftUI from here on, so its own overlay shows this stage, with Cancel. |
| ADAPTING DESKTOP… (native) | Between the bridge's `sessionDidConnect` and the first `needsRedrawInRect`, while the desktop surface is sized. |
| YOU'RE NOT AT YOUR DESK. | The first real frame. The overlay fades out in 150ms. |

An attempt-generation counter makes Cancel safe. A probe, display or launch
result that arrives late from a cancelled or superseded attempt drops itself.
Cancelling mid-adapt restores the host display.

## Deviations from the concept sheet / spec

1. **Stage order.** ADAPTING runs *before* NEGOTIATING in the phone-display
   path, because the host display has to be resized before RDP connects. The
   timeline shows the real order instead of the concept sheet's illustrative
   one (§0.1: preserve working behavior, document the conflict).
2. **Native safety valve.** If no redraw arrives within 4s after connect (for
   example, a completely static remote screen), the native overlay is removed
   anyway so it never hides a live session. This is not an artificial delay:
   the overlay normally leaves on the first frame.
3. **Display row: Fit / Fill / 1:1.** These are listed but disabled ("not
   available for this session yet"). iFreeRDP's session view has no
   scaling-policy hook today, and a working control would need new viewport
   code (§10.2.4). The current negotiated resolution is shown. Remote resize
   is still driven by the existing phone-display path.
4. **"Keys" chip.** The existing utility key pad (Esc/Tab/Enter,
   Ctrl/Alt/Shift, Ctrl+Alt+Del, arrows) has no slot in the six-row menu. It
   stays reachable through a chip on the Keyboard row rather than being
   deleted.
5. **Desktop row** sends a Super key press and release (`VK_LWIN`), which
   opens GNOME's Activities overview (windows + workspaces). It is a real
   remote action, but it depends on the host keeping GNOME's default
   binding.
6. **Precision mode** is the existing `mouseCompatibility` input mode,
   relabelled. The model and the persisted `modebi.inputMode` value are
   unchanged.
7. **Geist ExtraBold (800).** The static Geist package has no 800 cut, so
   the display/wordmark weight uses Geist Black (900). Swap in a variable
   font if exact 800 is required.
8. **Machine thumbnails** use a static abstract glyph. No live previews are
   captured (§7.3, §15).
9. **OS descriptor** reads "Linux machine" only when a paired GNOMAD Host
   answered for the active profile, and "Remote machine" otherwise. No OS
   version is stored, so none is shown.
10. **Terminate host session** appears in Machine details as an honestly
    disabled row, gated on the real `sessionControl` capability (this
    replaces the removed Desktop-tab button).
11. **Removed Desktop tab.** Its SwiftUI pre-connect control cluster
    duplicated the native in-session controls and was never visible while
    connected, so it was removed with the tab (§6.1: exactly three tabs).
12. **Font registration** walks the app bundle instead of using
    `Bundle.module`, so a build path that drops the SwiftPM resource bundle
    falls back to system fonts rather than crashing at launch.
13. **Dark only.** The canonical brand is dark (§15). `RootView` sets
    `.preferredColorScheme(.dark)`, and no light theme was designed.

## Not verified here (needs a device)

Everything in §17.2 and §17.3. In particular: font registration under the
xtool bundle layout, Node drag versus tap on hardware, panel flipping near
each edge, that no touches pass through to the remote session, the
negotiation overlay sitting above iFreeRDP's connecting card, VoiceOver
order in the native panel, and Dynamic Type at the largest sizes.

## 2026-10-21: Ubuntu-window corrective pass (`docs/gnomad-ubuntu-window-delta-spec.md`)

Implements the delta spec that superseded commit `04ad385`'s first pass at
Ubuntu/GNOME window chrome. `GnomadWindowChrome.swift` is a new `GnomadWindow`
component (right-side 35pt minus/maximize/close controls with 44×44pt hit
targets via an outward `contentShape` inset, 52pt title bar, geometrically
centered title, `.standard`/`.terminal` styles) replacing the old
macOS-reading left-dot `GnomadWindowCard`. Machines now opens both windows to
a real compact preview (`MachinesCompactPreview`, `OnDesktopCompactPreview`)
instead of title-bar-only, with purpose-built compact/expanded layouts
(no nested clipped `ScrollView`). The Phone Display CTA moved out of
`AppGridView` into a standalone card between the two Machines windows.
Activity is now styled as an Ubuntu Terminal window (`GnomadPalette.terminalSurface`,
`#2C001E`) with real command/output session lines. The third tab's visible
label changed from "Setup" to "Settings" (the `.setup` case name and
`SetupScreen` type are unchanged, per the spec's explicit allowance).
Settings groups render as Ubuntu windows with all-inert chrome via the same
`GnomadWindow`. Pair Host's guide is now an ordered 3-step list with
`gnomad pair` rendered as a distinct monospace pill (`GnomadCommandPill`)
instead of a sentence with visible backticks.

**Validated here:** `swift test --package-path apps/ios/ModebiCore` (110
tests, unaffected), `python3 scripts/validate_structure.py` (two needles
updated to match the new mandated copy: `"Your machines"` → `"Your
Machines"`, tab bar `"Setup"` → `"Settings"`), and the
`scripts/linux-cross/README.md` "quick path" real-SDK typecheck recipe for
both `ModebiUI` alone and the full `ModebiLinuxApp` (FreeRDP bridge
included) -- both build clean against the real iOS SDK with no new warnings.

**Not verified here (needs a device/simulator; none available in this
sandbox):** actual rendering of Geist/IBM Plex Mono at the new sizes, visual
confirmation of the 9 required review states (previews were added at the
states' call sites per the spec instead -- `GnomadWindowChrome.swift` has 4
control-state previews, `MachineListView.swift`/`AppGridView.swift` have the
Machines-tab compact/expanded states, `MachinesScreen.swift` has the two
full-screen compositions, `ActivityScreen.swift` has the terminal/empty
states, `SetupScreen.swift` and `PairHostView.swift` have the remaining two
including large Dynamic Type), live VoiceOver behavior for the inert vs.
active controls, Reduce Motion toggling live, and whether the 44×44pt
`contentShape`-inset hit targets feel right side-by-side on hardware (the
layout math is sound, but touch feel is not something a Linux sandbox can
confirm).
