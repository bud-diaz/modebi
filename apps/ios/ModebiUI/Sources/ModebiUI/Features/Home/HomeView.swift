import ModebiCore
import SwiftUI

struct HomeView: View {
  @Environment(ModebiAppState.self) private var appState
  @State private var isPresentingPairHost = false
  @State private var isPresentingTerminal = false
  @State private var isPresentingFiles = false
  @State private var isPresentingAddDesktop = false
  @State private var searchText = ""
  @State private var launchErrorMessage: String?

  private var filteredHostApps: [HostApp] {
    let apps = appState.companionCoordinator.hostApps
    guard !searchText.isEmpty else { return apps }
    return apps.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
  }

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

          SavedDesktopsView(
            profiles: appState.savedProfiles,
            activeProfileID: appState.hostProfile?.id,
            onSelect: { selectAndConnect($0) },
            onDelete: { profile in Task { await appState.deleteProfile(profile) } },
            onAddDesktop: { isPresentingAddDesktop = true }
          )

          if let launchErrorMessage {
            LaunchErrorBanner(message: launchErrorMessage) { appState.selectedTab = .desktop }
          }

          AppGridView(
            isCompanionPaired: appState.companionCoordinator.isPaired,
            hostApps: filteredHostApps,
            onSelectDesktop: { appState.selectedTab = .desktop },
            onPairHost: { isPresentingPairHost = true },
            onSelectHostApp: { launch($0) },
            onSelectTerminal: { isPresentingTerminal = true },
            onSelectFiles: { isPresentingFiles = true }
          )
        }
        .padding(20)
      }
      .navigationTitle("Home")
      .searchable(text: $searchText, prompt: "Search host apps")
      .sheet(isPresented: $isPresentingPairHost) {
        PairHostView()
      }
      .sheet(isPresented: $isPresentingTerminal) {
        TerminalView()
      }
      .sheet(isPresented: $isPresentingFiles) {
        NavigationStack {
          FilesBrowserView(path: nil)
        }
      }
      .sheet(isPresented: $isPresentingAddDesktop) {
        NavigationStack {
          HostSetupView()
        }
      }
    }
  }

  /// Switching profiles ends any current session first (see
  /// `ModebiAppState.selectProfile`), so this always reconnects with that
  /// profile's own saved credentials rather than reusing whatever was
  /// already live.
  private func selectAndConnect(_ profile: HostProfile) {
    Task {
      await appState.selectProfile(profile)
      await appState.connectToSavedHostIfNeeded()
      appState.selectedTab = .desktop
    }
  }

  /// Failure doesn't trap the user on Home -- the banner's "Open Desktop"
  /// button is always available even though the launch itself didn't
  /// reach it, per the plan's explicit requirement.
  private func launch(_ app: HostApp) {
    launchErrorMessage = nil
    guard let profile = appState.hostProfile else { return }
    Task {
      let launched = await appState.companionCoordinator.launchApp(app, host: profile)
      if launched {
        await appState.connectToSavedHostIfNeeded()
        appState.selectedTab = .desktop
      } else {
        launchErrorMessage = appState.companionCoordinator.lastError?.userMessage ?? "Couldn't launch \(app.name)."
      }
    }
  }
}

private struct LaunchErrorBanner: View {
  var message: String
  var onOpenDesktop: () -> Void

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      Label(message, systemImage: "exclamationmark.triangle.fill")
        .foregroundStyle(.red)
      Spacer()
      Button("Open Desktop", action: onOpenDesktop)
    }
    .padding()
    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
  }
}
