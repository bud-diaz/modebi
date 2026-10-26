import GnomadCore
import GnomadRDPBridge
import GnomadUI
import SwiftUI

@main
struct GnomadApp: App {
  /// Same real Keychain entries `CompanionCoordinator`'s own
  /// `CompanionCertificatePinStore` reads/writes -- a separate instance
  /// here is fine, there's no in-memory state to share.
  private static let certificatePinStore = CompanionCertificatePinStore(access: SecurityKeychainAccess())

  @State private var appState = GnomadAppState(
    client: FreeRDPAdapter(
      certificatePolicy: .prompt,
      launchSession: { draft, sink in
        try await GnomadFreeRDPSessionLauncher.present(draft, eventSink: sink)
      },
      dismissSession: { GnomadFreeRDPLauncher.dismissActiveSession() },
      toggleKeyboard: { GnomadFreeRDPLauncher.toggleKeyboardOnActiveSession() },
      sendShortcut: { shortcut in
        guard let objcShortcut = GnomadFreeRDPSessionLauncher.objcShortcut(for: shortcut) else { return }
        GnomadFreeRDPLauncher.sendShortcut(onActiveSession: objcShortcut)
      },
      resizeSession: { width, height in
        GnomadFreeRDPLauncher.resizeActiveSession(toWidth: width, height: height)
      },
      configurePhoneDisplay: { enabled in
        GnomadFreeRDPLauncher.setPhoneDisplayModeForNextSession(enabled)
      },
      setInputModeOnSession: { mode in
        GnomadFreeRDPSessionLauncher.setInputMode(mode)
      },
      pinnedFingerprintLookup: { profile in
        guard let id = profile.id else { return nil }
        return try? Self.certificatePinStore.readFingerprint(for: id)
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
