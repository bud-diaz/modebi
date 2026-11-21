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
      configureNotDeskScale: { percent in
        GnomadFreeRDPLauncher.setNotDeskScaleForNextSession(UInt(percent))
      },
      setInputModeOnSession: { mode in
        GnomadFreeRDPSessionLauncher.setInputMode(mode)
      },
      setSecureDesktopActiveOnSession: { active in
        GnomadFreeRDPLauncher.setSecureDesktopActive(onActiveSession: active)
      },
      pinnedFingerprintLookup: { profile in
        guard let id = profile.id else { return nil }
        return try? Self.certificatePinStore.readFingerprint(for: id)
      }
    ),
    // Windows primary mirror connects but renders poorly (glitchy/wrong-sized)
    // in live retest -- gated off again pending a fix, see SetupScreen's
    // "Coming Soon" copy for the user-facing side of this flag. Linux's
    // phone-display path is unaffected -- this build's patched FreeRDP does
    // support the DISP channel `configurePhoneDisplay` above relies on.
    notDeskBridgeCapabilities: .init(linuxPhoneDisplay: true, windowsPrimaryMirror: false)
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
