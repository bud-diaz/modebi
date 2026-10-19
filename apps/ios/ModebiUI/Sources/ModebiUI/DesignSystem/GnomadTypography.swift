import SwiftUI
import UIKit

/// Type roles for the GNOMAD OS design language (docs/redesign_concept.md
/// section 4): Geist for interface type, IBM Plex Mono for hostnames and
/// technical/system labels. Neither font ships in the app yet, so both
/// roles fall back to a system design that approximates the intended feel
/// (`.rounded` for Geist's geometric warmth, `.monospaced` for Plex Mono)
/// until real font files are sourced and licensed. Swapping in the real
/// fonts later only means changing the `Font.custom` cases below -- every
/// call site keeps working unchanged.
public enum GnomadTypography {
  private static let geistFamily = "Geist"
  private static let plexMonoFamily = "IBM Plex Mono"

  /// Interface type: headings, labels, buttons, body text. Respects
  /// Dynamic Type via `relativeTo`.
  public static func geist(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
    guard isRegistered(geistFamily) else {
      return .system(size: size, weight: weight, design: .rounded)
    }
    return .custom(geistFamily, size: size, relativeTo: style).weight(weight)
  }

  /// Technical type: hostnames, connection details, system-style labels.
  public static func plexMono(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .footnote) -> Font {
    guard isRegistered(plexMonoFamily) else {
      return .system(size: size, weight: weight, design: .monospaced)
    }
    return .custom(plexMonoFamily, size: size, relativeTo: style).weight(weight)
  }

  private static func isRegistered(_ family: String) -> Bool {
    UIFont.familyNames.contains(family)
  }
}
