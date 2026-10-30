import GnomadCore
import SwiftUI
import UIKit

enum GnomadFreeRDPSessionLauncherError: LocalizedError {
  case noPresenter
  case launchFailed(String)

  var errorDescription: String? {
    switch self {
    case .noPresenter:
      "GNOMAD could not find a visible view controller to present the RDP session"
    case .launchFailed(let message):
      message
    }
  }
}

@MainActor
enum GnomadFreeRDPSessionLauncher {
  static func present(_ draft: FreeRDPBookmarkDraft, eventSink: @escaping FreeRDPAdapter.SessionEventSink) async throws {
    NSLog("[GnomadRDPSpike] Swift launcher presenting iFreeRDP session host=%@ port=%ld", draft.host, draft.port)

    guard let presenter = UIApplication.shared.gnomadTopMostViewController else {
      throw GnomadFreeRDPSessionLauncherError.noPresenter
    }

    // This Xcode target links an external, unpatched FreeRDP without RDPEI --
    // the touch transport never reports anything but .negotiating here, same
    // caveat as nativePhoneDisplaySupported. Still forwarded so the mode and
    // the eventual touchTransportHandler call stay source-compatible with the
    // Linux-cross launcher.
    GnomadFreeRDPLauncher.setInputModeForNextSession(objcInputMode(for: draft.inputMode))

    let pinnedCertificateFingerprint: String? =
      if case .pinnedSHA256(let fingerprint) = draft.certificatePolicy { fingerprint } else { nil }

    do {
      try GnomadFreeRDPLauncher.present(
        from: presenter,
        displayName: draft.displayName,
        host: draft.host,
        port: draft.port,
        username: draft.username,
        password: draft.password,
        width: draft.width,
        height: draft.height,
        security: draft.security.rawValue,
        pinnedCertificateFingerprint: pinnedCertificateFingerprint,
        touchTransportHandler: { state, version, features, reason in
          eventSink(.touchTransport(coreTouchTransport(state: state, version: version, features: features, reason: reason)))
        },
        eventHandler: { event, message in
          // The Objective-C bridge serializes callbacks onto the main queue.
          switch event {
          case .connected: eventSink(.connected)
          case .failed: eventSink(.failed(message: message ?? "RDP connection failed"))
          case .disconnected: eventSink(.disconnected)
          @unknown default: eventSink(.failed(message: "Unknown RDP session event"))
          }
        }
      )
    } catch {
      throw GnomadFreeRDPSessionLauncherError.launchFailed(error.localizedDescription)
    }
  }

  static func setInputMode(_ mode: RDPInputMode) {
    GnomadFreeRDPLauncher.setInputModeOnActiveSession(objcInputMode(for: mode))
  }

  static func objcInputMode(for mode: RDPInputMode) -> GnomadInputMode {
    switch mode {
    case .directTouch: .directTouch
    case .mouseCompatibility: .mouseCompatibility
    }
  }

  static func coreTouchTransport(
    state: GnomadTouchTransportState,
    version: Int,
    features: Int,
    reason: String?
  ) -> RDPTouchTransport {
    switch state {
    case .negotiating: .negotiating
    case .native: .nativeRDPEI(version: version, features: features)
    case .fallback: .absoluteMouseFallback(reason: reason ?? "RDPEI unavailable")
    case .unavailable: .unavailable(reason: reason ?? "unknown reason")
    @unknown default: .unavailable(reason: "unknown transport state")
    }
  }

  static func objcShortcut(for shortcut: RDPKeyboardShortcut) -> GnomadRDPKeyboardShortcut? {
    switch shortcut {
    case .escape: .escape
    case .tab: .tab
    case .enter: .enter
    case .arrowUp: .arrowUp
    case .arrowDown: .arrowDown
    case .arrowLeft: .arrowLeft
    case .arrowRight: .arrowRight
    case .ctrlAltDelete: .ctrlAltDelete
    case .superShiftLeft: .superShiftLeft
    case .superShiftRight: .superShiftRight
    case .custom: nil
    }
  }
}

private extension UIApplication {
  var gnomadTopMostViewController: UIViewController? {
    connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
      .first { $0.isKeyWindow }?
      .rootViewController?
      .gnomadTopMostPresentedViewController
  }
}

private extension UIViewController {
  var gnomadTopMostPresentedViewController: UIViewController {
    if let navigationController = self as? UINavigationController,
       let visibleViewController = navigationController.visibleViewController {
      return visibleViewController.gnomadTopMostPresentedViewController
    }

    if let tabBarController = self as? UITabBarController,
       let selectedViewController = tabBarController.selectedViewController {
      return selectedViewController.gnomadTopMostPresentedViewController
    }

    if let presentedViewController {
      return presentedViewController.gnomadTopMostPresentedViewController
    }

    return self
  }
}
