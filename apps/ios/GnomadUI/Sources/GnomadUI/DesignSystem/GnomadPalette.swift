import SwiftUI
import UIKit

/// The GNOMAD OS color system (docs/gnomad-redesign-spec.md section 2;
/// docs/THEMES.md for the full multi-theme architecture this now sits on
/// top of).
///
/// Every member below is a computed property that forwards to
/// `GnomadThemeStore.shared.current` -- the active theme -- rather than a
/// fixed literal. This is deliberate: `GnomadUI` is a shared SwiftPM
/// package consumed by two different app products, and ~20 feature files
/// already reference these exact names (`GnomadPalette.primary`,
/// `.textSecondary`, etc.) throughout the app. Keeping the names and
/// turning them into theme-aware computed properties means every existing
/// call site automatically repaints when the user switches themes, with no
/// per-file changes and no scattered `if theme == ...` conditionals
/// (Multi-Theme-System Phase 12). Swift's Observation runtime tracks the
/// read of `GnomadThemeStore.shared.current` through this indirection just
/// like a direct `@Observable` property access, so SwiftUI still
/// re-renders on theme change.
///
/// New code should prefer the full semantic token set on `GnomadTheme`
/// (via `GnomadThemeStore.shared.current`) where it needs a token that
/// doesn't have a legacy name here (e.g. `windowHeader`, `navigationActive`).
///
/// The native in-session Node (`GnomadFreeRDPDiagnosticSessionViewController.m`)
/// mirrors the Ubuntu Classic values as its own `Gnomad*Color()`
/// functions and is NOT theme-aware (docs/THEMES.md "Unthemed surfaces") --
/// it's a UIKit view controller outside the SwiftUI theme system, handed
/// control for the duration of an RDP session.
public enum GnomadPalette {
  // MARK: Canonical tokens (spec 2.1)

  /// `color.bg` -- default application background.
  public static var bg: Color { GnomadThemeStore.shared.current.background }
  /// `color.surface` -- cards, modal panels, grouped content.
  public static var surface: Color { GnomadThemeStore.shared.current.surface }
  /// `color.primary` -- Connect actions, active selection, progress. Use
  /// deliberately, not on every tappable element.
  public static var primary: Color { GnomadThemeStore.shared.current.primary }
  /// `color.secondary` -- secondary accents, inactive linework, mascot feet.
  public static var secondary: Color { GnomadThemeStore.shared.current.secondary }
  /// `color.text` -- primary foreground.
  public static var text: Color { GnomadThemeStore.shared.current.textPrimary }
  /// `color.success` -- available / connected only.
  public static var success: Color { GnomadThemeStore.shared.current.success }
  /// `color.danger` -- offline / disconnected / error only.
  public static var danger: Color { GnomadThemeStore.shared.current.error }

  // MARK: Derived functional tokens (spec 2.2)

  public static var surfaceRaised: Color { GnomadThemeStore.shared.current.surfaceElevated }
  public static var surfaceDeep: Color { GnomadThemeStore.shared.current.surfaceInset }
  public static var textSecondary: Color { GnomadThemeStore.shared.current.textSecondary }
  public static var textMuted: Color { GnomadThemeStore.shared.current.textMuted }
  public static var border: Color { GnomadThemeStore.shared.current.border }
  public static var borderStrong: Color { GnomadThemeStore.shared.current.borderStrong }
  public static var black: Color { GnomadThemeStore.shared.current.black }
  public static var scrim: Color { GnomadThemeStore.shared.current.scrim }
  /// Bottom tab bar and expanded Node panel.
  public static var chrome: Color { GnomadThemeStore.shared.current.navigationBackground }
  /// Tab bar top hairline.
  public static var chromeBorder: Color { GnomadThemeStore.shared.current.border }
  /// The Activity terminal window body. Deliberately not pure black
  /// (`gnomad-ubuntu-window-delta-spec.md`).
  public static var terminalSurface: Color { GnomadThemeStore.shared.current.terminalBackground }
  /// Default terminal foreground when a cell has no explicit ANSI color.
  public static var terminalForeground: Color { GnomadThemeStore.shared.current.terminalForeground }
  /// Dark label on the primary fill (spec 2.4: never white on the accent).
  public static var onPrimary: Color { GnomadThemeStore.shared.current.onPrimary }

  // MARK: Gradients (spec 2.3)

  /// Themed app-background gradient. Subtle on purpose -- never a neon
  /// wallpaper.
  public static var backgroundGradient: LinearGradient { GnomadThemeStore.shared.current.backgroundGradient }

  /// Mascot hood: tangerine dominates top/right, lavender the lower-left
  /// edge. **Brand-protected -- fixed across every theme, never derived
  /// from `GnomadThemeStore`.** The gradient is an intentional tribute to
  /// GNOMAD's Ubuntu origins (Multi-Theme-System Phase 5) and must render
  /// identically no matter which theme is active.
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

  /// Themed primary (Connect) button fill.
  public static var primaryButtonGradient: LinearGradient { GnomadThemeStore.shared.current.primaryButtonGradient }

  // MARK: Legacy names from the first redesign pass, kept so older call
  // sites keep compiling. Prefer the spec token names above.

  public static var background: Color { bg }
  public static var statusAvailable: Color { success }
  public static var statusError: Color { danger }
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
