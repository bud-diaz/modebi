import GnomadCore
import GnomadUI
import SwiftUI

@main
struct GnomadApp: App {
  @State private var appState = GnomadAppState(
    client: FreeRDPAdapter(
      certificatePolicy: .prompt,
      // This Xcode target links an external, unpatched FreeRDP with no RDPEI
      // capability reporting -- Direct Touch would negotiate forever and
      // never resolve to native or fallback. Default to Mouse Compatibility,
      // same caveat as nativePhoneDisplaySupported below.
      initialInputMode: .mouseCompatibility,
      launchSession: { draft, sink in
        try await GnomadFreeRDPSessionLauncher.present(draft, eventSink: sink)
      },
      dismissSession: { GnomadFreeRDPLauncher.dismissActiveSession() },
      toggleKeyboard: { GnomadFreeRDPLauncher.toggleKeyboardOnActiveSession() },
      sendShortcut: { shortcut in
        guard let objcShortcut = GnomadFreeRDPSessionLauncher.objcShortcut(for: shortcut) else { return }
        GnomadFreeRDPLauncher.sendShortcut(onActiveSession: objcShortcut)
      },
      setInputModeOnSession: { mode in
        GnomadFreeRDPSessionLauncher.setInputMode(mode)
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
