import SwiftUI
import UIKit

/// The GNOMAD OS color system (docs/gnomad-redesign-spec.md section 2).
///
/// Defined as Swift literals rather than asset-catalog color sets: `ModebiUI`
/// is a shared SwiftPM package consumed by two different app products --
/// the Xcode-built `Modebi` target (macOS) and the xtool-built
/// `ModebiLinuxApp` target (Linux, no real Xcode/`actool` available to
/// compile an `.xcassets` catalog). Literals work identically in both.
///
/// The native in-session Node (`ModebiFreeRDPDiagnosticSessionViewController.m`)
/// mirrors these values as its own `ModebiGnomad*Color()` functions; keep the
/// two in sync.
public enum GnomadPalette {
  // MARK: Canonical tokens (spec 2.1)

  /// `color.bg` -- default application background. `#211A2E`.
  public static let bg = Color(hex: 0x211A2E)
  /// `color.surface` -- cards, modal panels, grouped content. `#342A43`.
  public static let surface = Color(hex: 0x342A43)
  /// `color.primary` -- Connect actions, active selection, progress. Use
  /// deliberately, not on every tappable element. `#FF9A55`.
  public static let primary = Color(hex: 0xFF9A55)
  /// `color.secondary` -- secondary accents, inactive linework, mascot feet. `#B6A3E3`.
  public static let secondary = Color(hex: 0xB6A3E3)
  /// `color.text` -- primary foreground. `#FFF8EF`.
  public static let text = Color(hex: 0xFFF8EF)
  /// `color.success` -- available / connected only. `#A6DFA3`.
  public static let success = Color(hex: 0xA6DFA3)
  /// `color.danger` -- offline / disconnected / error only. `#F08B96`.
  public static let danger = Color(hex: 0xF08B96)

  // MARK: Derived functional tokens (spec 2.2)

  public static let surfaceRaised = Color(hex: 0x40334F)
  public static let surfaceDeep = Color(hex: 0x191322)
  public static let textSecondary = Color(hex: 0xC8BDD8)
  public static let textMuted = Color(hex: 0xA99CB9)
  public static let border = Color(hex: 0x675477)
  public static let borderStrong = Color(hex: 0x9576AC)
  public static let black = Color(hex: 0x100D16)
  public static let scrim = Color(red: 12 / 255, green: 8 / 255, blue: 20 / 255, opacity: 0.66)
  /// Bottom tab bar and expanded Node panel. `#241B31`.
  public static let chrome = Color(hex: 0x241B31)
  /// Tab bar top hairline. `#554365`.
  public static let chromeBorder = Color(hex: 0x554365)
  /// Deep Ubuntu-terminal aubergine: the Activity terminal window body.
  /// Deliberately not pure black (`gnomad-ubuntu-window-delta-spec.md`). `#2C001E`.
  public static let terminalSurface = Color(hex: 0x2C001E)
  /// Dark label on the tangerine primary fill (spec 2.4: never white on orange).
  public static let onPrimary = bg

  // MARK: Gradients (spec 2.3)

  /// 165° app background. Subtle on purpose -- never a neon wallpaper.
  public static var backgroundGradient: LinearGradient { LinearGradient(
    stops: [
      .init(color: Color(hex: 0x211A2E), location: 0),
      .init(color: Color(hex: 0x1A1425), location: 0.65),
      .init(color: Color(hex: 0x120F1C), location: 1),
    ],
    startPoint: UnitPoint(x: 0.37, y: 0),
    endPoint: UnitPoint(x: 0.63, y: 1)
  ) }

  /// Mascot hood: tangerine dominates top/right, lavender the lower-left edge.
  public static var hoodGradient: LinearGradient { LinearGradient(
    stops: [
      .init(color: Color(hex: 0xFFD09A), location: 0),
      .init(color: Color(hex: 0xFF9A55), location: 0.37),
      .init(color: Color(hex: 0xEF8269), location: 0.62),
      .init(color: Color(hex: 0xB6A3E3), location: 1),
    ],
    startPoint: .topTrailing,
    endPoint: .bottomLeading
  ) }

  /// Primary (Connect) button fill.
  public static var primaryButtonGradient: LinearGradient { LinearGradient(
    stops: [
      .init(color: Color(hex: 0xFFAE6B), location: 0),
      .init(color: Color(hex: 0xFF9A55), location: 0.65),
      .init(color: Color(hex: 0xFF8B53), location: 1),
    ],
    startPoint: UnitPoint(x: 0, y: 0.41),
    endPoint: UnitPoint(x: 1, y: 0.59)
  ) }

  // MARK: Legacy names from the first redesign pass, kept so older call
  // sites keep compiling. Prefer the spec token names above.

  public static let background = bg
  public static let statusAvailable = success
  public static let statusError = danger
}

extension Color {
  /// `0xRRGGBB` literal -> sRGB `Color`. Internal to keep hex parsing out of
  /// the module's public API.
  init(hex: UInt32, opacity: Double = 1) {
    self.init(
      .sRGB,
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255,
      opacity: opacity
    )
  }
}
