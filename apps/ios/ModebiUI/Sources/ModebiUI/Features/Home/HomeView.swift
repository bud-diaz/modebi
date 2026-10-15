import SwiftUI

struct HomeView: View {
  @Environment(ModebiAppState.self) private var appState

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          VStack(alignment: .leading, spacing: 8) {
            Text("Modebi")
              .font(.largeTitle.weight(.bold))
            Text("Your Ubuntu computer, shaped for iPhone.")
              .font(.body)
              .foregroundStyle(.secondary)
          }

          HomeDockView(
            hostProfile: appState.hostProfile,
            connectionState: appState.connectionCoordinator.state,
            onTap: { appState.selectedTab = .desktop }
          )

          AppGridView(
            isCompanionPaired: appState.isCompanionPaired,
            hostApps: appState.hostApps,
            onSelectDesktop: { appState.selectedTab = .desktop },
            onPairHost: {},
            onSelectHostApp: { _ in }
          )
        }
        .padding(20)
      }
      .navigationTitle("Home")
    }
  }
}
