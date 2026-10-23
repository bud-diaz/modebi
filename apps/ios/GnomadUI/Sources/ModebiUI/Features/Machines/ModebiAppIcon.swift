import SwiftUI

/// Icon tile + label for the companion section's grid: a 10pt-radius plum
/// tile (spec 4.2 compact icon tile), lavender glyph, Geist caption.
struct ModebiAppIcon: View {
  var title: String
  var systemImage: String
  var isEnabled: Bool = true
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(spacing: GnomadSpacing.s2) {
        Image(systemName: systemImage)
          .font(.system(size: 20, weight: .medium))
          .frame(width: 52, height: 52)
          .foregroundStyle(isEnabled ? GnomadPalette.secondary : GnomadPalette.textMuted.opacity(0.6))
          .background(GnomadPalette.surface, in: RoundedRectangle(cornerRadius: GnomadRadius.chip, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: GnomadRadius.chip, style: .continuous)
              .strokeBorder(GnomadPalette.border.opacity(0.55), lineWidth: 1)
          }
        Text(title)
          .font(GnomadTypography.geist(12, weight: .medium, relativeTo: .caption))
          .foregroundStyle(isEnabled ? GnomadPalette.textSecondary : GnomadPalette.textMuted.opacity(0.7))
          .lineLimit(2)
          .multilineTextAlignment(.center)
      }
      .frame(maxWidth: .infinity, minHeight: 88)
      .contentShape(Rectangle())
    }
    .buttonStyle(PressScaleButtonStyle())
    .disabled(!isEnabled)
  }
}
