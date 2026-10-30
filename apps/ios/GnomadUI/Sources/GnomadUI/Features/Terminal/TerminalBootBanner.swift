import SwiftUI

/// A small ASCII-art GNOMAD boot banner shown above the terminal grid while
/// not yet connected -- echoing the brand mountain + wordmark lockup, MOTD
/// style, like a real terminal's startup message. Disappears the instant a
/// real shell prompt is live.
struct TerminalBootBanner: View {
  var body: some View {
    HStack(alignment: .top, spacing: GnomadSpacing.s4) {
      Text(Self.mountain)
        .font(GnomadTypography.plexMonoFixed(10, weight: .bold))
        .foregroundStyle(GnomadPalette.hoodGradient)
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
        HStack(alignment: .firstTextBaseline, spacing: GnomadSpacing.s3) {
          Text("GNOMAD")
            .font(GnomadTypography.plexMonoFixed(28, weight: .black))
            .foregroundStyle(GnomadPalette.hoodGradient)
          Spacer(minLength: GnomadSpacing.s2)
          Text("v\(SetupScreen.appVersion)")
            .font(GnomadTypography.plexMonoFixed(10, weight: .medium))
            .foregroundStyle(GnomadPalette.textMuted)
        }
        divider
        Text(GnomadLogo.expansion)
          .font(GnomadTypography.plexMonoFixed(11))
          .foregroundStyle(GnomadPalette.textMuted)
        divider
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("GNOMAD, version \(SetupScreen.appVersion). \(GnomadLogo.expansion)")
  }

  private var divider: some View {
    Rectangle()
      .fill(GnomadPalette.border.opacity(0.5))
      .frame(height: 1)
  }

  /// A simple, symmetric ASCII triangle -- generated rather than hand-typed
  /// line-by-line, so there's no risk of a stray column breaking the
  /// silhouette (a hand-typed block font bit this exact file once already).
  private static let mountain: String = {
    (1...6).map { row in
      let padding = String(repeating: " ", count: 6 - row)
      let peak = String(repeating: "\u{25B2}", count: row * 2 - 1)
      return padding + peak
    }.joined(separator: "\n")
  }()
}

#Preview("Terminal boot banner") {
  TerminalBootBanner()
    .padding()
    .background(GnomadPalette.terminalSurface)
}
