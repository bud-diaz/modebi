import ModebiCore
import ModebiRDPBridge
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
      },
      resizeSession: { width, height in
        ModebiFreeRDPLauncher.resizeActiveSession(toWidth: width, height: height)
      },
      configurePhoneDisplay: { enabled in
        ModebiFreeRDPLauncher.setPhoneDisplayModeForNextSession(enabled)
      },
      setInputModeOnSession: { mode in
        ModebiFreeRDPSessionLauncher.setInputMode(mode)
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
