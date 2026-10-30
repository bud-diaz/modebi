import SwiftUI

/// A small ASCII-art GNOMAD wordmark shown above the terminal grid while
/// not yet connected -- a boot-banner/MOTD moment, like a real terminal's
/// startup message. Disappears the instant a real shell prompt is live.
struct TerminalBootBanner: View {
  var body: some View {
    VStack(alignment: .leading, spacing: GnomadSpacing.s1) {
      Text(Self.wordmark)
        .font(GnomadTypography.plexMonoFixed(10, weight: .semibold))
        .foregroundStyle(GnomadPalette.primary)
      Text(GnomadLogo.expansion)
        .font(GnomadTypography.plexMonoFixed(11))
        .foregroundStyle(GnomadPalette.textMuted)
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("GNOMAD. \(GnomadLogo.expansion)")
  }

  private static let wordmark = #"""
+----------------------+
|  G N O M A D         |
+----------------------+
"""#
}

#Preview("Terminal boot banner") {
  TerminalBootBanner()
    .padding()
    .background(GnomadPalette.terminalSurface)
}
