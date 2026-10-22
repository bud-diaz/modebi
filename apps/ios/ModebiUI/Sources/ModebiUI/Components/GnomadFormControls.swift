import SwiftUI

/// Labeled text field (spec 12.3): visible label above, 12pt radius plum
/// field, tangerine focus ring, optional inline error. Secure entry for
/// credentials.
struct GnomadTextField: View {
  var label: String
  var placeholder: String = ""
  @Binding var text: String
  var isSecure: Bool = false
  var keyboard: UIKeyboardType = .default
  var autocapitalization: TextInputAutocapitalization = .sentences
  var disablesAutocorrection: Bool = false
  var footnote: String?

  @FocusState private var isFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(label)
        .font(GnomadTypography.geist(13, weight: .semibold, relativeTo: .footnote))
        .foregroundStyle(GnomadPalette.textSecondary)
      Group {
        if isSecure {
          SecureField(placeholder, text: $text)
        } else {
          TextField(placeholder, text: $text)
            .keyboardType(keyboard)
            .textInputAutocapitalization(autocapitalization)
            .autocorrectionDisabled(disablesAutocorrection)
        }
      }
      .focused($isFocused)
      .font(GnomadTypography.body)
      .foregroundStyle(GnomadPalette.text)
      .tint(GnomadPalette.primary)
      .padding(.horizontal, GnomadSpacing.s3)
      .frame(minHeight: 46)
      .background(GnomadPalette.surfaceDeep, in: RoundedRectangle(cornerRadius: GnomadRadius.field, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: GnomadRadius.field, style: .continuous)
          .strokeBorder(isFocused ? GnomadPalette.primary : GnomadPalette.border.opacity(0.7), lineWidth: isFocused ? 1.5 : 1)
      }
      .animation(GnomadMotion.fast, value: isFocused)
      if let footnote {
        Text(footnote)
          .font(GnomadTypography.caption)
          .foregroundStyle(GnomadPalette.textMuted)
      }
    }
    .accessibilityElement(children: .contain)
  }
}

/// A grouped plum card with an uppercase monospace heading (spec 12.2).
/// `chrome: true` dresses the group as a Settings window (spec: gray, truly
/// inert minimize/maximize/close -- never a `Button`, never in the
/// accessibility tree, body always fully open) instead of the plain eyebrow
/// heading -- opt in per call site.
struct GnomadGroup<Content: View>: View {
  var title: String
  var chrome: Bool = false
  var minimize: GnomadWindowControlState = .inert
  var maximize: GnomadWindowControlState = .inert
  var close: GnomadWindowControlState = .inert
  /// `false` collapses the window to its title bar only -- see
  /// `GnomadWindow.showsContent`.
  var showsContent: Bool = true
  @ViewBuilder var content: Content

  var body: some View {
    if chrome {
      GnomadWindow(title: title, minimize: minimize, maximize: maximize, close: close, showsContent: showsContent) {
        VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
          content
        }
      }
    } else {
      VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
        GnomadEyebrow(title)
          .padding(.horizontal, GnomadSpacing.s1)
        VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
          content
        }
        .padding(GnomadSpacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gnomadCard()
      }
    }
  }
}

/// Row inside a `GnomadGroup`: icon tile, title/subtitle, optional trailing.
struct GnomadRow<Trailing: View>: View {
  var systemImage: String
  var title: String
  var subtitle: String?
  var tint: Color = GnomadPalette.secondary
  @ViewBuilder var trailing: Trailing

  var body: some View {
    HStack(spacing: GnomadSpacing.s3) {
      Image(systemName: systemImage)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(tint)
        .frame(width: 32, height: 32)
        .background(GnomadPalette.surfaceDeep, in: RoundedRectangle(cornerRadius: GnomadRadius.chip, style: .continuous))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(GnomadTypography.bodyStrong)
          .foregroundStyle(GnomadPalette.text)
        if let subtitle {
          Text(subtitle)
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: 0)
      trailing
    }
    .frame(minHeight: 44)
    .accessibilityElement(children: .combine)
  }
}

extension GnomadRow where Trailing == EmptyView {
  init(systemImage: String, title: String, subtitle: String? = nil, tint: Color = GnomadPalette.secondary) {
    self.init(systemImage: systemImage, title: title, subtitle: subtitle, tint: tint) { EmptyView() }
  }
}

/// Inline status/error line used by forms.
struct GnomadInlineMessage: View {
  enum Tone { case success, error, info }
  var text: String
  var tone: Tone

  var body: some View {
    Label(text, systemImage: icon)
      .font(GnomadTypography.caption)
      .foregroundStyle(color)
  }

  private var icon: String {
    switch tone {
    case .success: "checkmark.circle.fill"
    case .error: "exclamationmark.triangle.fill"
    case .info: "info.circle"
    }
  }

  private var color: Color {
    switch tone {
    case .success: GnomadPalette.success
    case .error: GnomadPalette.danger
    case .info: GnomadPalette.textSecondary
    }
  }
}
