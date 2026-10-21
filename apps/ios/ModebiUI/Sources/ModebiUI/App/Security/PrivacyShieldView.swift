import SwiftUI
import UIKit

/// Fully opaque and interactive: no remote pixels or touches escape while shielded.
struct PrivacyShieldView: View {
  @Environment(GnomadPrivacyController.self) private var privacy

  var body: some View {
    ZStack {
      GnomadPalette.bg.ignoresSafeArea()
      VStack(spacing: GnomadSpacing.s4) {
        GnomadMark()
        Text("GNOMAD is locked")
          .font(GnomadTypography.cardTitle)
          .foregroundStyle(GnomadPalette.text)
        if privacy.isSceneActive {
          Button(privacy.authenticator.biometry.unlockTitle) {
            Task { await privacy.unlock() }
          }
          .buttonStyle(.gnomadPrimary)
          if let recoveryMessage = privacy.recoveryMessage {
            Text(recoveryMessage)
              .font(GnomadTypography.body)
              .foregroundStyle(GnomadPalette.textSecondary)
            Button("Open iOS Settings") {
              UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
            }
          }
        }
      }
      .padding(GnomadSpacing.s6)
    }
    .accessibilityAddTraits(.isModal)
  }
}

/// A separate opaque UIWindow stays ABOVE UIKit-presented RDP (and SwiftUI sheets).
/// A ZStack overlay alone would be underneath native view-controller presentation.
@MainActor final class GnomadPrivacyWindow {
  private var window: UIWindow?
  private weak var scene: UIWindowScene?
  private let privacy: GnomadPrivacyController

  init(privacy: GnomadPrivacyController) { self.privacy = privacy }

  func attach(_ scene: UIWindowScene) {
    guard self.scene !== scene || window == nil else { return }
    window?.isHidden = true
    self.scene = scene
    let window = UIWindow(windowScene: scene)
    window.windowLevel = .alert + 1
    window.backgroundColor = UIColor(GnomadPalette.bg)
    window.rootViewController = UIHostingController(rootView: PrivacyShieldView().environment(privacy))
    window.isHidden = true
    self.window = window
    refresh()
  }

  func refresh() {
    guard let window else { return }
    window.isHidden = !privacy.isShieldVisible
    // Never call makeKeyAndVisible: the RDP keyboard/key window remains undisturbed.
  }

  func detach() {
    window?.isHidden = true
    window = nil
    scene = nil
  }
}

/// Finds the actual hosting scene, including in multi-window setups, without
/// looking up a global key window that might belong to a presented RDP screen.
struct PrivacyWindowAnchor: UIViewRepresentable {
  var onScene: (UIWindowScene) -> Void

  func makeUIView(context: Context) -> AnchorView {
    let view = AnchorView()
    view.onScene = onScene
    return view
  }

  func updateUIView(_ view: AnchorView, context: Context) { view.onScene = onScene }

  final class AnchorView: UIView {
    var onScene: ((UIWindowScene) -> Void)?
    override func didMoveToWindow() {
      super.didMoveToWindow()
      if let scene = window?.windowScene { onScene?(scene) }
    }
  }
}
