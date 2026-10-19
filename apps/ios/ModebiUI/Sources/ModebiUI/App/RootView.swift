import Foundation
import ModebiCore
import SwiftUI
import UIKit

public struct RootView: View {
  @Environment(ModebiAppState.self) private var appState
  @Environment(\.scenePhase) private var scenePhase

  public init() {}

  public var body: some View {
    Group {
      if appState.hostProfile == nil {
        OnboardingView()
      } else {
        TabView(selection: selectedTabBinding) {
          // Tab labels follow the redesign's IA (Machines/Desktop/Setup,
          // docs/redesign_concept.md section 6) -- only the label text
          // changes here; `ModebiTab.home`/`.settings` case names stay as
          // they are to avoid colliding with the separate identifier-
          // renaming plan's boundary.
          HomeView()
            .tabItem { Label("Machines", systemImage: "square.grid.2x2") }
            .tag(ModebiTab.home)

          DesktopView()
            .tabItem { Label("Desktop", systemImage: "display") }
            .tag(ModebiTab.desktop)

          SettingsView()
            .tabItem { Label("Setup", systemImage: "gearshape") }
            .tag(ModebiTab.settings)
        }
        .tint(GnomadPalette.primary)
      }
    }
    .task {
      await runRDPAutolaunchSpikeIfRequested()
    }
    .task {
      await refreshCompanionAppsIfPaired()
    }
    .task {
      await appState.refreshReachability()
    }
    .onChange(of: scenePhase) { _, newPhase in
      if newPhase == .background {
        // Without a background-task assertion, this Task has no
        // guaranteed execution time once the scene actually backgrounds --
        // iOS can suspend the process before `handleScenePhase` ever runs,
        // which is exactly the 2026-10-16 background-reconnect regression.
        // `begin` must happen synchronously, on this same call stack,
        // before the Task is spawned.
        let assertion = BackgroundDisconnectAssertion(provider: UIApplication.shared)
        assertion.begin(name: "ModebiRDPBackgroundDisconnect")
        Task {
          await appState.connectionCoordinator.handleScenePhase(.background)
          assertion.end()
        }
      } else {
        Task { await appState.connectionCoordinator.handleScenePhase(newPhase.modebiLifecyclePhase) }
      }
      if newPhase == .active {
        Task { await refreshCompanionAppsIfPaired() }
        Task { await appState.refreshReachability() }
      }
    }
  }

  /// Keeps the Home grid's discovered apps current on launch and every
  /// foreground, not just right after pairing (`CompanionCoordinator.pair`
  /// already refreshes once on success).
  private func refreshCompanionAppsIfPaired() async {
    guard let profile = appState.hostProfile, appState.companionCoordinator.isPaired else { return }
    await appState.companionCoordinator.refreshApps(for: profile)
  }

  private func runRDPAutolaunchSpikeIfRequested() async {
    let environment = ProcessInfo.processInfo.environment
    guard let host = environment["MODEBI_RDP_AUTOLAUNCH_HOST"], !host.isEmpty else { return }

    let port = Int(environment["MODEBI_RDP_AUTOLAUNCH_PORT"] ?? "3389") ?? 3389
    let username = environment["MODEBI_RDP_AUTOLAUNCH_USERNAME"] ?? ""
    let password = environment["MODEBI_RDP_AUTOLAUNCH_PASSWORD"] ?? ""
    let securityRawValue = Int(environment["MODEBI_RDP_AUTOLAUNCH_SECURITY"] ?? "0") ?? 0
    let security = RDPConnectionSecurity(rawValue: securityRawValue) ?? .automatic
    let profile = RDPConnectionProfile(
      host: host,
      port: port,
      username: username,
      displayName: environment["MODEBI_RDP_AUTOLAUNCH_DISPLAY_NAME"] ?? "GNOMAD RDP Spike",
      preferredWidth: Int(environment["MODEBI_RDP_AUTOLAUNCH_WIDTH"] ?? "1280") ?? 1280,
      preferredHeight: Int(environment["MODEBI_RDP_AUTOLAUNCH_HEIGHT"] ?? "720") ?? 720,
      security: security
    )

    NSLog("[ModebiRDPSpike] Autolaunch requested host=%@ port=%ld security=%ld", host, port, security.rawValue)
    appState.selectedTab = .desktop
    try? await Task.sleep(for: .milliseconds(750))
    await appState.connect(profile, password: password)
  }

  private var selectedTabBinding: Binding<ModebiTab> {
    Binding(
      get: { appState.selectedTab },
      set: { appState.selectedTab = $0 }
    )
  }
}

private extension ScenePhase {
  var modebiLifecyclePhase: AppLifecyclePhase {
    switch self {
    case .active: .active
    case .inactive: .inactive
    case .background: .background
    @unknown default: .inactive
    }
  }
}
