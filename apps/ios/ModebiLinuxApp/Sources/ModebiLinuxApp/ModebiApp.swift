import ModebiCore
import ModebiUI
import SwiftUI

@main
struct ModebiApp: App {
  @State private var appState = ModebiAppState(
    client: FreeRDPAdapter(
      certificatePolicy: .allowUnverifiedForLocalSpikeOnly,
      launchSession: { draft in
        try await ModebiFreeRDPSessionLauncher.present(draft)
      }
    )
  )

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(appState)
    }
  }
}
