import SwiftUI

/// One selectable row in Settings -> Appearance (Multi-Theme-System Phase
/// 6). The miniature window swatch always renders in the *previewed*
/// theme's own colors -- never the currently-active theme -- so a user can
/// see exactly what a theme looks like without switching to it first. Name,
/// description, and row chrome use the ambient active theme via
/// `GnomadPalette`, matching every other Settings row.
struct GnomadThemePreviewCard: View {
  var theme: GnomadTheme
  var isSelected: Bool
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: GnomadSpacing.s3) {
        miniWindow
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(theme.displayName)
            .font(GnomadTypography.bodyStrong)
            .foregroundStyle(GnomadPalette.text)
          Text(theme.description)
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        selectionIndicator
      }
      .padding(GnomadSpacing.s3)
      .frame(minHeight: GnomadSpacing.hitTarget)
      .background(
        isSelected ? GnomadPalette.surfaceRaised : Color.clear,
        in: RoundedRectangle(cornerRadius: GnomadRadius.field, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: GnomadRadius.field, style: .continuous)
          .strokeBorder(isSelected ? theme.primary : GnomadPalette.border.opacity(0.4), lineWidth: isSelected ? 1.5 : 1)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(theme.displayName). \(theme.description).")
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
  }

  /// Title bar + mock terminal prompt + a miniature button, per the spec's
  /// own preview checklist -- rendered with `theme`'s tokens directly
  /// (never `GnomadPalette`, which reflects the *active* theme instead).
  private var miniWindow: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 3) {
        ForEach(0..<3, id: \.self) { _ in
          Circle().fill(theme.windowControlForeground.opacity(0.65)).frame(width: 5, height: 5)
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 6)
      .frame(height: 14)
      .background(theme.windowHeader)

      VStack(alignment: .leading, spacing: 5) {
        Text("$ connect")
          .font(GnomadTypography.plexMono(7, relativeTo: .caption2))
          .foregroundStyle(theme.terminalForeground)
          .lineLimit(1)
        HStack(spacing: 4) {
          Capsule().fill(theme.primary).frame(width: 26, height: 7)
          Circle().fill(theme.secondary).frame(width: 7, height: 7)
        }
      }
      .padding(6)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(theme.surface)
    }
    .frame(width: 64, height: 54)
    .background(theme.background)
    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .strokeBorder(theme.border.opacity(0.6), lineWidth: 1)
    }
  }

  /// A checkmark, not just a color fill -- spec: "Do not rely exclusively
  /// on color to communicate selection." Tinted with the *previewed*
  /// theme's own primary, since that's the accent this row is representing.
  private var selectionIndicator: some View {
    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
      .font(.system(size: 20, weight: .semibold))
      .foregroundStyle(isSelected ? theme.primary : GnomadPalette.border)
  }
}

#Preview("Theme list") {
  ScrollView {
    VStack(spacing: GnomadSpacing.s2) {
      ForEach(GnomadTheme.all) { theme in
        GnomadThemePreviewCard(theme: theme, isSelected: theme.id == .fieldNotes, action: {})
      }
    }
    .padding(GnomadSpacing.screenGutter)
  }
  .background(GnomadPalette.backgroundGradient)
}
