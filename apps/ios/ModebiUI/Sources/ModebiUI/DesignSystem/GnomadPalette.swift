import SwiftUI

/// The GNOMAD OS color system (docs/redesign_concept.md section 3).
///
/// Defined as Swift literals rather than asset-catalog color sets: `ModebiUI`
/// is a shared SwiftPM package consumed by two different app products --
/// the Xcode-built `Modebi` target (macOS) and the xtool-built
/// `ModebiLinuxApp` target (Linux, no real Xcode/`actool` available to
/// compile an `.xcassets` catalog). Literals work identically in both.
public enum GnomadPalette {
  /// App canvas. `#211A2E`.
  public static let background = Color(red: 0.129, green: 0.102, blue: 0.180)
  /// Machine cards, menus, panels. `#342A43`.
  public static let surface = Color(red: 0.204, green: 0.165, blue: 0.263)
  /// Connect CTA, selected actions, focus moments. Use deliberately, not on
  /// every tappable element. `#FF9A55`.
  public static let primary = Color(red: 1.000, green: 0.604, blue: 0.333)
  /// Supporting highlights, illustrations, secondary controls. `#B6A3E3`.
  public static let secondary = Color(red: 0.714, green: 0.639, blue: 0.890)
  /// Primary text. `#FFF8EF`.
  public static let text = Color(red: 1.000, green: 0.973, blue: 0.937)
  /// Positive connection status only -- not decoration. `#A6DFA3`.
  public static let statusAvailable = Color(red: 0.651, green: 0.875, blue: 0.639)
  /// Errors and unavailable states only -- not decoration. `#F08B96`.
  public static let statusError = Color(red: 0.941, green: 0.545, blue: 0.588)
}
