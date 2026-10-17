import ModebiCore
import ModebiUI
import SwiftUI

@main
struct ModebiApp: App {
  @State private var appState = ModebiAppState(
    client: FreeRDPAdapter(
      certificatePolicy: .prompt,
      launchSession: { draft, sink in
        try await ModebiFreeRDPSessionLauncher.present(draft, eventSink: sink)
      },
      dismissSession: { ModebiFreeRDPLauncher.dismissActiveSession() },
      toggleKeyboard: { ModebiFreeRDPLauncher.toggleKeyboardOnActiveSession() },
      sendShortcut: { shortcut in
        guard let objcShortcut = ModebiFreeRDPSessionLauncher.objcShortcut(for: shortcut) else { return }
        ModebiFreeRDPLauncher.sendShortcut(onActiveSession: objcShortcut)
      }
    ),
    // This Xcode target uses an external FreeRDP checkout without the patched DISP channel.
    // Keep mirror behavior until that native bridge is upgraded.
    nativePhoneDisplaySupported: false
  )

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(appState)
    }
  }
}
