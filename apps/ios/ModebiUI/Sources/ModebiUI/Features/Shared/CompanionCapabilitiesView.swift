import ModebiCore
import SwiftUI

/// Four-row capability readout shared by `PairHostView` (shown right after
/// pairing) and `SettingsView` (shown any time while paired). Composes
/// inside the caller's own `Section`, not its own.
struct CompanionCapabilitiesView: View {
  var capabilities: CapabilitiesResponse

  var body: some View {
    Group {
      LabeledContent("App launch", value: capabilities.appLaunch)
      LabeledContent("Files", value: capabilities.files)
      LabeledContent("Terminal", value: capabilities.terminal)
      LabeledContent("Session control", value: capabilities.sessionControl)
    }
  }
}
