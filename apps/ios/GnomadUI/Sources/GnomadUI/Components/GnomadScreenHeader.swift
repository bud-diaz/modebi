import SwiftUI

/// Dashboard header row (spec 7.2): compact-or-full lockup at left, an
/// optional 44pt trailing control (the Setup gear on Machines).
struct GnomadScreenHeader<Trailing: View>: View {
  @ViewBuilder var trailing: Trailing

  var body: some View {
    HStack(alignment: .center, spacing: GnomadSpacing.s3) {
      GnomadLogo(.full, markSize: 40)
      Spacer(minLength: 0)
      trailing
    }
    .frame(minHeight: 52)
  }
}

extension GnomadScreenHeader where Trailing == EmptyView {
  init() {
    self.init { EmptyView() }
  }
}

/// `YOUR MACHINES`-style uppercase monospace section heading (spec 3, 7.2).
struct GnomadEyebrow: View {
  var text: String

  init(_ text: String) {
    self.text = text
  }

  var body: some View {
    Text(text)
      .textCase(.uppercase)
      .font(GnomadTypography.eyebrow)
      .tracking(GnomadTypography.eyebrowTracking)
      .foregroundStyle(GnomadPalette.textSecondary)
      .accessibilityAddTraits(.isHeader)
  }
}

/// A 44pt round icon button for header/card affordances.
struct GnomadIconButton: View {
  var systemImage: String
  var accessibilityLabel: String
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .font(.system(size: 18, weight: .medium))
        .foregroundStyle(GnomadPalette.textSecondary)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(accessibilityLabel)
  }
}
