import UIKit

/// Live on-device viewport measurement, mirroring
/// `RDPSessionViewController.mm`'s `modebiViewerFrame` on the native RDP
/// bridge side: the region actually available for the remote desktop, below
/// the top safe area and above the bottom safe area (home indicator). The
/// native bridge's own session toolbar (`_session_toolbar`) is kept
/// permanently hidden (see `-sessionBitmapContextWillChange:`), so its
/// `TOOLBAR_HEIGHT` is never reserved here. Exists on this side because
/// `ModebiCore` has no UIKit (it's exercised on Linux) and so cannot measure
/// the real screen itself.
@MainActor
enum ModebiViewportMetrics {
  /// The current key window's viewer size in physical pixels, or `nil` if no
  /// window is available yet (e.g. called before the scene has a key
  /// window). Rounded down to even pixel dimensions, matching the native
  /// bridge's own rounding convention.
  static func currentViewerPixelSize() -> (width: Int, height: Int)? {
    guard
      let windowScene = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene }).first,
      let window = windowScene.keyWindow ?? windowScene.windows.first
    else { return nil }

    let screen = window.screen
    let bounds = screen.bounds
    let insets = window.safeAreaInsets
    let scale = screen.nativeScale > 0 ? screen.nativeScale : screen.scale

    let viewerY = insets.top
    let viewerWidth = bounds.width - insets.left - insets.right
    let viewerHeight = bounds.height - viewerY - insets.bottom
    guard viewerWidth > 0, viewerHeight > 0 else { return nil }

    func evenPixels(_ points: CGFloat) -> Int {
      2 * Int((points * scale / 2).rounded(.down))
    }

    return (width: evenPixels(viewerWidth), height: evenPixels(viewerHeight))
  }
}
