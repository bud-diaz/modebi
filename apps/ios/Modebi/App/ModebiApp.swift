import SwiftUI

@main
struct ModebiApp: App {
  @State private var appState = ModebiAppState()

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(appState)
    }
  }
}

@Observable
@MainActor
final class ModebiAppState {
  var selectedTab: ModebiTab = .home
  var rdpState: RDPConnectionState = .disconnected
  var inputMode: InputMode = .directTouch
  var hostProfile: HostProfile?
  let connectionCoordinator = ConnectionCoordinator(
    client: FreeRDPAdapter(
      certificatePolicy: .allowUnverifiedForLocalSpikeOnly,
      launchSession: { draft in
        try await ModebiFreeRDPSessionLauncher.present(draft)
      }
    )
  )
}
