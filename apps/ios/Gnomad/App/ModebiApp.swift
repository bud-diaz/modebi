import ModebiCore
import ModebiUI
import SwiftUI

@main
struct ModebiApp: App {
  @State private var appState = ModebiAppState(
    client: FreeRDPAdapter(
      certificatePolicy: .prompt,
      // This Xcode target links an external, unpatched FreeRDP with no RDPEI
      // capability reporting -- Direct Touch would negotiate forever and
      // never resolve to native or fallback. Default to Mouse Compatibility,
      // same caveat as nativePhoneDisplaySupported below.
      initialInputMode: .mouseCompatibility,
      launchSession: { draft, sink in
        try await ModebiFreeRDPSessionLauncher.present(draft, eventSink: sink)
      },
      dismissSession: { ModebiFreeRDPLauncher.dismissActiveSession() },
      toggleKeyboard: { ModebiFreeRDPLauncher.toggleKeyboardOnActiveSession() },
      sendShortcut: { shortcut in
        guard let objcShortcut = ModebiFreeRDPSessionLauncher.objcShortcut(for: shortcut) else { return }
        ModebiFreeRDPLauncher.sendShortcut(onActiveSession: objcShortcut)
      },
      setInputModeOnSession: { mode in
        ModebiFreeRDPSessionLauncher.setInputMode(mode)
      }
    ),
    // This Xcode target uses an external FreeRDP checkout without the patched DISP channel.
    // Keep mirror behavior until that native bridge is upgraded.
    nativePhoneDisplaySupported: false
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
