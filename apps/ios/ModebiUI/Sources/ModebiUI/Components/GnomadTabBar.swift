import SwiftUI

/// The three root destinations (spec 6.1). Exactly three; Activity is real
/// session history, not invented telemetry.
public enum GnomadRootTab: Hashable, CaseIterable, Sendable {
  case machines
  case activity
  case setup

  var title: String {
    switch self {
    case .machines: "Machines"
    case .activity: "Activity"
    case .setup: "Settings"
    }
  }

  var systemImage: String {
    switch self {
    case .machines: "macwindow.on.rectangle"
    case .activity: "clock.arrow.circlepath"
    case .setup: "gearshape"
    }
  }
}

/// Custom bottom tab bar (spec 7.5): `#241B31`, hairline top border, 56pt
/// plus the bottom safe area, tangerine selection with a small dot (no
/// filled pill). Shown on dashboard pages only -- `RootView` removes it
/// entirely while connecting or connected.
struct GnomadTabBar: View {
  @Binding var selection: GnomadRootTab

  var body: some View {
    HStack(spacing: 0) {
      ForEach(GnomadRootTab.allCases, id: \.self) { tab in
        item(tab)
      }
    }
    .frame(height: 56)
    .frame(maxWidth: .infinity)
    .background {
      GnomadPalette.chrome
        .ignoresSafeArea(edges: .bottom)
        .overlay(alignment: .top) {
          Rectangle()
            .fill(GnomadPalette.chromeBorder.opacity(0.45))
            .frame(height: 1)
        }
    }
  }

  private func item(_ tab: GnomadRootTab) -> some View {
    let isSelected = selection == tab
    return Button {
      guard selection != tab else { return }
      selection = tab
    } label: {
      VStack(spacing: 3) {
        Image(systemName: tab.systemImage)
          .font(.system(size: 20, weight: .medium))
          .frame(height: 22)
        Text(tab.title)
          .font(GnomadTypography.geist(11, weight: isSelected ? .semibold : .medium, relativeTo: .caption2))
        Circle()
          .fill(isSelected ? GnomadPalette.primary : .clear)
          .frame(width: 4, height: 4)
      }
      .foregroundStyle(isSelected ? GnomadPalette.primary : GnomadPalette.textMuted)
      .frame(maxWidth: .infinity, minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(tab.title)
    .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
  }
}
