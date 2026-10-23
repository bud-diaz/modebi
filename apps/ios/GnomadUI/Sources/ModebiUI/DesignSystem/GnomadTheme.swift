import SwiftUI
import UIKit

/// Stable identifier for a GNOMAD theme (docs/THEMES.md). Persisted to disk
/// by `GnomadThemeStore` -- the raw value is the on-disk/analytics-stable
/// ID, independent of `displayName` (which can be retitled freely).
public enum GnomadThemeID: String, CaseIterable, Codable, Sendable {
  case fieldNotes = "field-notes"
  case ubuntuClassic = "ubuntu-classic"
  case evergreen = "evergreen"
  case afterhours = "afterhours"
  case ultraviolet = "ultraviolet"
  case signal = "signal"
}

/// The full semantic token set every GNOMAD theme provides (docs/THEMES.md
/// "Semantic tokens"). Screens should consume these -- or the
/// backward-compatible `GnomadPalette` names that forward to them -- never a
/// raw hex literal. Deliberately excludes the mascot/logo hood gradient:
/// that one is brand-protected and never varies by theme (see
/// `GnomadPalette.hoodGradient`).
public struct GnomadTheme: Identifiable, Sendable {
  public let id: GnomadThemeID
  public let displayName: String
  public let description: String

  // MARK: Backgrounds
  public let background: Color
  public let surface: Color
  public let surfaceElevated: Color
  public let surfaceInset: Color
  public let surfaceOverlay: Color

  // MARK: Typography
  public let textPrimary: Color
  public let textSecondary: Color
  public let textMuted: Color
  public let textInverse: Color
  public let textDisabled: Color

  // MARK: Interactions
  public let primary: Color
  public let primaryPressed: Color
  public let primaryDisabled: Color
  public let secondary: Color
  public let secondaryPressed: Color
  public let focusRing: Color
  public let selection: Color
  /// Label color painted on top of a `primary`-filled control. Always a
  /// dark neutral: every theme's `primary` is a light/bright accent on a
  /// dark UI, so this is never white-on-bright (spec 2.4 lives on in the
  /// new token model).
  public let onPrimary: Color

  // MARK: Borders
  public let border: Color
  public let borderSubtle: Color
  public let borderStrong: Color

  // MARK: Status
  public let success: Color
  public let warning: Color
  public let error: Color
  public let info: Color
  public let disconnected: Color
  public let connecting: Color
  public let connected: Color

  // MARK: Navigation
  public let navigationBackground: Color
  public let navigationActive: Color
  public let navigationInactive: Color
  public let navigationIndicator: Color

  // MARK: Window components
  public let windowBackground: Color
  public let windowHeader: Color
  public let windowBorder: Color
  public let windowControlBackground: Color
  public let windowControlForeground: Color
  public let windowControlActive: Color

  // MARK: Terminal UI (application-owned terminal chrome only -- never
  // actual remote/RDP terminal content, see docs/THEMES.md "Unthemed
  // surfaces").
  public let terminalBackground: Color
  public let terminalForeground: Color
  public let terminalPrompt: Color
  public let terminalAccent: Color
  public let terminalMuted: Color

  // MARK: Overlays
  public let overlayBackground: Color
  public let modalBackground: Color
  public let modalBorder: Color
  public let scrim: Color

  /// Darkest neutral in the theme -- e.g. a dark glyph on a destructive
  /// (error-filled) control, where `onPrimary`'s rules don't apply.
  public let black: Color

  // MARK: Gradients
  public let backgroundGradient: LinearGradient
  public let primaryButtonGradient: LinearGradient
}

extension GnomadTheme {
  /// Builds every derived token from the nine core values a theme's spec
  /// entry actually supplies (docs/Multi-Theme-System.md Phase 3). Used by
  /// the five new themes. Ubuntu Classic does *not* use this path -- its
  /// tokens are the exact extracted values from the pre-theme-system
  /// `GnomadPalette`, not approximations (see `GnomadTheme.ubuntuClassic`
  /// below and docs/THEMES.md "Derivation rules").
  static func derived(
    id: GnomadThemeID,
    displayName: String,
    description: String,
    background: Color,
    surface: Color,
    surfaceElevated: Color,
    primary: Color,
    secondary: Color,
    textPrimary: Color,
    textSecondary: Color,
    border: Color,
    error: Color
  ) -> GnomadTheme {
    let surfaceInset = background.gnomadDarkened(0.18)
    let surfaceOverlay = surfaceElevated.gnomadMixed(with: border, amount: 0.2)
    let textMuted = textSecondary.opacity(0.75)
    let textInverse = background
    let textDisabled = textSecondary.opacity(0.4)
    let primaryPressed = primary.gnomadDarkened(0.16)
    let primaryDisabled = primary.opacity(0.35)
    let secondaryPressed = secondary.gnomadDarkened(0.16)
    let focusRing = primary
    let selection = primary.opacity(0.18)
    let onPrimary = background
    let borderSubtle = border.opacity(0.4)
    let borderStrong = border.gnomadMixed(with: textPrimary, amount: 0.3)
    let success = primary.gnomadHuePreservingTint(hueDegrees: 142)
    let warning = primary.gnomadHuePreservingTint(hueDegrees: 42)
    let info = primary.gnomadHuePreservingTint(hueDegrees: 206)
    let windowHeader = surfaceInset
    let terminalMuted = textMuted.opacity(0.7)
    let scrim = background.gnomadDarkened(0.3).opacity(0.66)
    let black = background.gnomadDarkened(0.55)

    return GnomadTheme(
      id: id,
      displayName: displayName,
      description: description,
      background: background,
      surface: surface,
      surfaceElevated: surfaceElevated,
      surfaceInset: surfaceInset,
      surfaceOverlay: surfaceOverlay,
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textMuted: textMuted,
      textInverse: textInverse,
      textDisabled: textDisabled,
      primary: primary,
      primaryPressed: primaryPressed,
      primaryDisabled: primaryDisabled,
      secondary: secondary,
      secondaryPressed: secondaryPressed,
      focusRing: focusRing,
      selection: selection,
      onPrimary: onPrimary,
      border: border,
      borderSubtle: borderSubtle,
      borderStrong: borderStrong,
      success: success,
      warning: warning,
      error: error,
      info: info,
      disconnected: error,
      connecting: warning,
      connected: success,
      navigationBackground: surface,
      navigationActive: primary,
      navigationInactive: textMuted,
      navigationIndicator: primary,
      windowBackground: surface,
      windowHeader: windowHeader,
      windowBorder: border,
      windowControlBackground: surfaceInset,
      windowControlForeground: textMuted,
      windowControlActive: primary,
      terminalBackground: surfaceInset,
      terminalForeground: textPrimary,
      terminalPrompt: primary,
      terminalAccent: primary,
      terminalMuted: terminalMuted,
      overlayBackground: surface.opacity(0.92),
      modalBackground: surface,
      modalBorder: border,
      scrim: scrim,
      black: black,
      backgroundGradient: LinearGradient(
        stops: [
          .init(color: background, location: 0),
          .init(color: background.gnomadDarkened(0.12), location: 0.65),
          .init(color: background.gnomadDarkened(0.22), location: 1),
        ],
        startPoint: UnitPoint(x: 0.37, y: 0),
        endPoint: UnitPoint(x: 0.63, y: 1)
      ),
      primaryButtonGradient: LinearGradient(
        stops: [
          .init(color: primary.gnomadLightened(0.12), location: 0),
          .init(color: primary, location: 0.65),
          .init(color: primary.gnomadDarkened(0.08), location: 1),
        ],
        startPoint: UnitPoint(x: 0, y: 0.41),
        endPoint: UnitPoint(x: 1, y: 0.59)
      )
    )
  }
}

// MARK: - The six themes

extension GnomadTheme {
  /// "The original GNOMAD look. A little piece of Ubuntu, wherever you go."
  /// Every token below is the exact value extracted from the pre-theme
  /// `GnomadPalette` (docs/Multi-Theme-System.md Phase 2) -- hand-set, not
  /// derived, so this theme is bit-for-bit identical to the app's
  /// appearance before the theme system existed. A handful of genuinely new
  /// tokens with no legacy equivalent (`surfaceOverlay`, `textDisabled`,
  /// `primaryPressed`/`primaryDisabled`/`secondaryPressed`, `selection`,
  /// `borderSubtle`, `terminalMuted`, `overlayBackground`) are derived with
  /// the same formulas the other five themes use, since there is no "exact"
  /// value to preserve for something that didn't exist yet.
  public static let ubuntuClassic: GnomadTheme = {
    let background = Color(hex: 0x211A2E)
    let surface = Color(hex: 0x342A43)
    let surfaceElevated = Color(hex: 0x40334F)
    let surfaceInset = Color(hex: 0x191322)
    let primary = Color(hex: 0xFF9A55)
    let secondary = Color(hex: 0xB6A3E3)
    let textPrimary = Color(hex: 0xFFF8EF)
    let textSecondary = Color(hex: 0xC8BDD8)
    let textMuted = Color(hex: 0xA99CB9)
    let border = Color(hex: 0x675477)
    let borderStrong = Color(hex: 0x9576AC)
    let success = Color(hex: 0xA6DFA3)
    let error = Color(hex: 0xF08B96)
    let black = Color(hex: 0x100D16)
    let chrome = Color(hex: 0x241B31)
    let terminalSurface = Color(hex: 0x2C001E)

    return GnomadTheme(
      id: .ubuntuClassic,
      displayName: "Ubuntu Classic",
      description: "The original GNOMAD look. A little piece of Ubuntu, wherever you go.",
      background: background,
      surface: surface,
      surfaceElevated: surfaceElevated,
      surfaceInset: surfaceInset,
      surfaceOverlay: surfaceElevated.gnomadMixed(with: border, amount: 0.2),
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textMuted: textMuted,
      textInverse: background,
      textDisabled: textSecondary.opacity(0.4),
      primary: primary,
      primaryPressed: primary.gnomadDarkened(0.16),
      primaryDisabled: primary.opacity(0.35),
      secondary: secondary,
      secondaryPressed: secondary.gnomadDarkened(0.16),
      focusRing: primary,
      selection: primary.opacity(0.18),
      onPrimary: background,
      border: border,
      borderSubtle: border.opacity(0.4),
      borderStrong: borderStrong,
      success: success,
      warning: primary.gnomadHuePreservingTint(hueDegrees: 42),
      error: error,
      info: primary.gnomadHuePreservingTint(hueDegrees: 206),
      disconnected: error,
      connecting: primary.gnomadHuePreservingTint(hueDegrees: 42),
      connected: success,
      navigationBackground: chrome,
      navigationActive: primary,
      navigationInactive: textMuted,
      navigationIndicator: primary,
      windowBackground: surface,
      windowHeader: surfaceInset,
      windowBorder: border,
      windowControlBackground: surfaceInset,
      windowControlForeground: textMuted,
      windowControlActive: primary,
      terminalBackground: terminalSurface,
      terminalForeground: textPrimary,
      terminalPrompt: primary,
      terminalAccent: primary,
      terminalMuted: textMuted.opacity(0.7),
      overlayBackground: surface.opacity(0.92),
      modalBackground: surface,
      modalBorder: border,
      scrim: Color(red: 12 / 255, green: 8 / 255, blue: 20 / 255, opacity: 0.66),
      black: black,
      backgroundGradient: LinearGradient(
        stops: [
          .init(color: Color(hex: 0x211A2E), location: 0),
          .init(color: Color(hex: 0x1A1425), location: 0.65),
          .init(color: Color(hex: 0x120F1C), location: 1),
        ],
        startPoint: UnitPoint(x: 0.37, y: 0),
        endPoint: UnitPoint(x: 0.63, y: 1)
      ),
      primaryButtonGradient: LinearGradient(
        stops: [
          .init(color: Color(hex: 0xFFAE6B), location: 0),
          .init(color: Color(hex: 0xFF9A55), location: 0.65),
          .init(color: Color(hex: 0xFF8B53), location: 1),
        ],
        startPoint: UnitPoint(x: 0, y: 0.41),
        endPoint: UnitPoint(x: 1, y: 0.59)
      )
    )
  }()

  /// "Built for the wandering desktop. Rugged, unconventional, and ready to
  /// roam." The new-install default (docs/Multi-Theme-System.md Phase 7).
  public static let fieldNotes: GnomadTheme = .derived(
    id: .fieldNotes,
    displayName: "Field Notes",
    description: "Built for the wandering desktop. Rugged, unconventional, and ready to roam.",
    background: Color(hex: 0x171B1A),
    surface: Color(hex: 0x252B28),
    surfaceElevated: Color(hex: 0x343B35),
    primary: Color(hex: 0xC6F36B),
    secondary: Color(hex: 0xD7BE94),
    textPrimary: Color(hex: 0xF2F1E8),
    textSecondary: Color(hex: 0xA9AEA3),
    border: Color(hex: 0x454C43),
    error: Color(hex: 0xEE806E)
  )

  /// "Fresh, independent, and a little closer to nature."
  public static let evergreen: GnomadTheme = .derived(
    id: .evergreen,
    displayName: "Evergreen",
    description: "Fresh, independent, and a little closer to nature.",
    background: Color(hex: 0x101D1A),
    surface: Color(hex: 0x1B302A),
    surfaceElevated: Color(hex: 0x294239),
    primary: Color(hex: 0x83E8B5),
    secondary: Color(hex: 0xA8CBB7),
    textPrimary: Color(hex: 0xF3F5EB),
    textSecondary: Color(hex: 0xA3B8AC),
    border: Color(hex: 0x3B5449),
    error: Color(hex: 0xF17C78)
  )

  /// "Midnight computing, without the desk."
  public static let afterhours: GnomadTheme = .derived(
    id: .afterhours,
    displayName: "Afterhours",
    description: "Midnight computing, without the desk.",
    background: Color(hex: 0x101624),
    surface: Color(hex: 0x1D293C),
    surfaceElevated: Color(hex: 0x293950),
    primary: Color(hex: 0x9B9BFF),
    secondary: Color(hex: 0x69D9E8),
    textPrimary: Color(hex: 0xF5F7FF),
    textSecondary: Color(hex: 0xA3AEC4),
    border: Color(hex: 0x38465E),
    error: Color(hex: 0xF37D85)
  )

  /// "Creative computing, just beyond the visible."
  public static let ultraviolet: GnomadTheme = .derived(
    id: .ultraviolet,
    displayName: "Ultraviolet",
    description: "Creative computing, just beyond the visible.",
    background: Color(hex: 0x14121C),
    surface: Color(hex: 0x242032),
    surfaceElevated: Color(hex: 0x332C46),
    primary: Color(hex: 0xC29BFF),
    secondary: Color(hex: 0x78DDCE),
    textPrimary: Color(hex: 0xF6F2FA),
    textSecondary: Color(hex: 0xAFA6BF),
    border: Color(hex: 0x484057),
    error: Color(hex: 0xF18BA0)
  )

  /// "Stay connected. Stay in control."
  public static let signal: GnomadTheme = .derived(
    id: .signal,
    displayName: "Signal",
    description: "Stay connected. Stay in control.",
    background: Color(hex: 0x11151B),
    surface: Color(hex: 0x202831),
    surfaceElevated: Color(hex: 0x303C47),
    primary: Color(hex: 0xF5D76E),
    secondary: Color(hex: 0x88D8F2),
    textPrimary: Color(hex: 0xF4F7FA),
    textSecondary: Color(hex: 0xA5B2BE),
    border: Color(hex: 0x40505D),
    error: Color(hex: 0xF47D79)
  )

  /// Every registered theme, in the display order the spec lists them.
  public static let all: [GnomadTheme] = [.fieldNotes, .ubuntuClassic, .evergreen, .afterhours, .ultraviolet, .signal]

  public static func theme(for id: GnomadThemeID) -> GnomadTheme {
    all.first { $0.id == id } ?? .fieldNotes
  }
}

// MARK: - Color math helpers

/// Systematic derivation primitives (docs/THEMES.md "Derivation rules") --
/// every new-theme token not supplied directly by the spec's nine core
/// values is built from exactly these three operations, never a hand-picked
/// hex. Named with a `gnomad` prefix since they extend `Color` in a shared
/// module-wide namespace.
extension Color {
  fileprivate func gnomadComponents() -> (red: Double, green: Double, blue: Double, alpha: Double) {
    let uiColor = UIColor(self)
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
    return (Double(r), Double(g), Double(b), Double(a))
  }

  /// Linear RGB blend toward `other`. `amount` 0 = `self`, 1 = `other`.
  func gnomadMixed(with other: Color, amount: Double) -> Color {
    let t = min(max(amount, 0), 1)
    let a = gnomadComponents()
    let b = other.gnomadComponents()
    return Color(
      .sRGB,
      red: a.red + (b.red - a.red) * t,
      green: a.green + (b.green - a.green) * t,
      blue: a.blue + (b.blue - a.blue) * t,
      opacity: a.alpha + (b.alpha - a.alpha) * t
    )
  }

  /// Blend toward black -- used for pressed states and recessed surfaces.
  func gnomadDarkened(_ amount: Double) -> Color { gnomadMixed(with: .black, amount: amount) }

  /// Blend toward white -- used for the lightened lead-in stop of a button
  /// gradient.
  func gnomadLightened(_ amount: Double) -> Color { gnomadMixed(with: .white, amount: amount) }

  /// Keeps this color's saturation and brightness, replaces only its hue --
  /// used to derive status colors (success/warning/info) from a theme's
  /// `primary` so they share that theme's vibrancy instead of being
  /// hand-picked per theme.
  func gnomadHuePreservingTint(hueDegrees: Double) -> Color {
    let uiColor = UIColor(self)
    var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
    uiColor.getHue(&h, saturation: &s, brightness: &br, alpha: &a)
    return Color(hue: hueDegrees / 360, saturation: Double(s), brightness: Double(br), opacity: Double(a))
  }
}
