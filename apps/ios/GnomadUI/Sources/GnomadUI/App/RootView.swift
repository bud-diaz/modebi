import Foundation
import GnomadCore
import SwiftUI
import UIKit

public struct RootView: View {
  @Environment(GnomadAppState.self) private var appState
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var privacy: GnomadPrivacyController
  @State private var privacyWindow: GnomadPrivacyWindow

  @MainActor public init(privacyController: GnomadPrivacyController = GnomadPrivacyController()) {
    GnomadFonts.registerIfNeeded()
    _privacy = State(initialValue: privacyController)
    _privacyWindow = State(initialValue: GnomadPrivacyWindow(privacy: privacyController))
  }

  public var body: some View {
    ZStack {
      GnomadPalette.backgroundGradient.ignoresSafeArea()
      if appState.hostProfile == nil {
        OnboardingView()
          .transition(.opacity)
      } else if let flow = appState.connectionFlow {
        // Tabs are hidden completely while connecting (spec 6.1, 8.1); once
        // connected the native session view covers everything.
        ConnectingScreen(flow: flow)
          .transition(.opacity)
      } else {
        dashboard
          .transition(.opacity)
      }
      if privacy.isShieldVisible {
        PrivacyShieldView().zIndex(100)
      }
    }
    .environment(privacy)
    .background(PrivacyWindowAnchor { scene in privacyWindow.attach(scene) })
    .onAppear {
      privacy.sceneDidChange(isActive: scenePhase == .active, isBackground: scenePhase == .background)
      privacyWindow.refresh()
    }
    .onDisappear { privacyWindow.detach() }
    .onChange(of: privacy.isShieldVisible) { _, _ in privacyWindow.refresh() }
    .animation(reduceMotion ? GnomadMotion.reducedFade : GnomadMotion.standard, value: appState.connectionFlow == nil)
    .preferredColorScheme(.dark)
    .tint(GnomadPalette.primary)
    .onChange(of: appState.connectionCoordinator.state) { _, newState in
      appState.connectionStateDidChange(to: newState)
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
      privacy.sceneDidChange(isActive: newPhase == .active, isBackground: newPhase == .background)
      privacyWindow.refresh()
      if newPhase == .background {
        // Without a background-task assertion, this Task has no
        // guaranteed execution time once the scene actually backgrounds --
        // iOS can suspend the process before `handleScenePhase` ever runs,
        // which is exactly the 2026-10-16 background-reconnect regression.
        // `begin` must happen synchronously, on this same call stack,
        // before the Task is spawned.
        let assertion = BackgroundDisconnectAssertion(provider: UIApplication.shared)
        assertion.begin(name: "GnomadRDPBackgroundDisconnect")
        Task {
          await appState.connectionCoordinator.handleScenePhase(.background)
          assertion.end()
        }
      } else {
        Task { await appState.connectionCoordinator.handleScenePhase(newPhase.gnomadLifecyclePhase) }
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
    guard let host = environment["GNOMAD_RDP_AUTOLAUNCH_HOST"], !host.isEmpty else { return }

    let port = Int(environment["GNOMAD_RDP_AUTOLAUNCH_PORT"] ?? "3389") ?? 3389
    let username = environment["GNOMAD_RDP_AUTOLAUNCH_USERNAME"] ?? ""
    let password = environment["GNOMAD_RDP_AUTOLAUNCH_PASSWORD"] ?? ""
    let securityRawValue = Int(environment["GNOMAD_RDP_AUTOLAUNCH_SECURITY"] ?? "0") ?? 0
    let security = RDPConnectionSecurity(rawValue: securityRawValue) ?? .automatic
    let profile = RDPConnectionProfile(
      host: host,
      port: port,
      username: username,
      displayName: environment["GNOMAD_RDP_AUTOLAUNCH_DISPLAY_NAME"] ?? "GNOMAD RDP Spike",
      preferredWidth: Int(environment["GNOMAD_RDP_AUTOLAUNCH_WIDTH"] ?? "1280") ?? 1280,
      preferredHeight: Int(environment["GNOMAD_RDP_AUTOLAUNCH_HEIGHT"] ?? "720") ?? 720,
      security: security
    )

    NSLog("[GnomadRDPSpike] Autolaunch requested host=%@ port=%ld security=%ld", host, port, security.rawValue)
    try? await Task.sleep(for: .milliseconds(750))
    await appState.connect(profile, password: password)
  }

  /// Machines / Activity / Setup with the custom GNOMAD tab bar pinned
  /// inside the bottom safe area (spec 6.1, 7.5). A real `TabView(.page)`
  /// (dots hidden -- `GnomadTabBar` is the only visible selection UI) gives
  /// native swipe-to-switch for free: `selectedTabBinding`'s setter fires
  /// identically whether the value changes from a tap or an interactive
  /// swipe, so `privacy.concealEndpoints()` still fires on a swipe-driven
  /// tab change exactly as it does on a tap-driven one. No extra gating is
  /// needed for the "no tabs while connecting" rule either -- `dashboard`
  /// (this whole subtree, `TabView` included) is only ever mounted when
  /// `connectionFlow == nil` (see `body` above), the same condition the tab
  /// bar itself already depends on.
  private var dashboard: some View {
    VStack(spacing: 0) {
      TabView(selection: selectedTabBinding) {
        MachinesScreen().tag(GnomadTab.machines)
        ActivityScreen().tag(GnomadTab.activity)
        SetupScreen().tag(GnomadTab.setup)
      }
      .tabViewStyle(.page(indexDisplayMode: .never))
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      GnomadTabBar(selection: selectedTabBinding)
    }
  }

  private var selectedTabBinding: Binding<GnomadTab> {
    Binding(
      get: { appState.selectedTab },
      set: {
        if $0 != .machines { privacy.concealEndpoints() }
        appState.selectedTab = $0
      }
    )
  }
}

private extension ScenePhase {
  var gnomadLifecyclePhase: AppLifecyclePhase {
    switch self {
    case .active: .active
    case .inactive: .inactive
    case .background: .background
    @unknown default: .inactive
    }
  }
}
