import ModebiCore
import ModebiRDPBridge
import SwiftUI
import UIKit

enum ModebiFreeRDPSessionLauncherError: LocalizedError {
  case noPresenter
  case launchFailed(String)

  var errorDescription: String? {
    switch self {
    case .noPresenter:
      "Modebi could not find a visible view controller to present the RDP session"
    case .launchFailed(let message):
      message
    }
  }
}

@MainActor
enum ModebiFreeRDPSessionLauncher {
  static func present(_ draft: FreeRDPBookmarkDraft) async throws {
    NSLog("[ModebiRDPSpike] Swift launcher presenting iFreeRDP session host=%@ port=%ld", draft.host, draft.port)

    guard let presenter = UIApplication.shared.modebiTopMostViewController else {
      throw ModebiFreeRDPSessionLauncherError.noPresenter
    }

    do {
      try ModebiFreeRDPLauncher.present(
        from: presenter,
        displayName: draft.displayName,
        host: draft.host,
        port: draft.port,
        username: draft.username,
        password: draft.password,
        width: draft.width,
        height: draft.height,
        security: draft.security.rawValue
      )
    } catch {
      throw ModebiFreeRDPSessionLauncherError.launchFailed(error.localizedDescription)
    }
  }
}

private extension UIApplication {
  var modebiTopMostViewController: UIViewController? {
    connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
      .first { $0.isKeyWindow }?
      .rootViewController?
      .modebiTopMostPresentedViewController
  }
}

private extension UIViewController {
  var modebiTopMostPresentedViewController: UIViewController {
    if let navigationController = self as? UINavigationController,
       let visibleViewController = navigationController.visibleViewController {
      return visibleViewController.modebiTopMostPresentedViewController
    }

    if let tabBarController = self as? UITabBarController,
       let selectedViewController = tabBarController.selectedViewController {
      return selectedViewController.modebiTopMostPresentedViewController
    }

    if let presentedViewController {
      return presentedViewController.modebiTopMostPresentedViewController
    }

    return self
  }
}
