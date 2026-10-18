import ModebiCore
import SwiftUI

struct DesktopToolbar: View {
  @Binding var inputMode: RDPInputMode
  var sessionControlSupport: String?
  var onKeyboard: () -> Void
  var onDisconnect: () -> Void

  var body: some View {
    HStack(spacing: 10) {
      Picker("Input", selection: $inputMode) {
        ForEach(RDPInputMode.allCases) { mode in
          Label(mode.title, systemImage: mode.systemImage)
            .tag(mode)
        }
      }
      .pickerStyle(.segmented)
      .frame(maxWidth: 220)

      Button(action: onKeyboard) {
        Label("Keyboard", systemImage: "keyboard")
      }

      SessionControlsView(sessionControlSupport: sessionControlSupport, onDisconnect: onDisconnect)
    }
    .labelStyle(.iconOnly)
    .buttonStyle(.borderedProminent)
    .controlSize(.regular)
    .padding(12)
    .background(.thinMaterial, in: Capsule())
  }
}
