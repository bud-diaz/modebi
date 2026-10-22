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

  /// Reading `.shared` here (rather than only inside `RootView`) forces the
  /// saved theme to resolve synchronously before `WindowGroup` composes its
  /// first frame, so the saved theme is already active by the time
  /// anything renders -- no default-theme flash (Multi-Theme-System Phase 7).
  @State private var themeStore = GnomadThemeStore.shared

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(appState)
        .environment(themeStore)
    }
  }
}
