import SwiftUI

/// Shared icon+label control for Home's app grid and dock. Replaces the
/// private `HomeShortcut` the first Home stub used, now that more than one
/// view needs it.
struct ModebiAppIcon: View {
  var title: String
  var systemImage: String
  var isEnabled: Bool = true
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(spacing: 10) {
        Image(systemName: systemImage)
          .font(.title2)
          .frame(width: 52, height: 52)
          .background(
            GnomadPalette.primary.opacity(isEnabled ? 0.16 : 0.06),
            in: RoundedRectangle(cornerRadius: GnomadRadius.small, style: .continuous)
          )
          .foregroundStyle(isEnabled ? .primary : .secondary)
        Text(title)
          .font(GnomadTypography.geist(12, weight: .medium, relativeTo: .caption))
          .foregroundStyle(isEnabled ? .primary : .secondary)
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 12)
    }
    .buttonStyle(PressScaleButtonStyle())
    .disabled(!isEnabled)
  }
}
