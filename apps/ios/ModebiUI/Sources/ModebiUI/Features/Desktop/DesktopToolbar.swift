import ModebiCore
import SwiftUI

/// `Node` detail popovers (docs/redesign_concept.md section 9: "Display"
/// and "Session" entries), read-only -- there's no live-editable resolution
/// control backed by real functionality yet, so this surfaces the real
/// viewport/connection data truthfully rather than offering controls that
/// would silently no-op.
private enum NodeDetail: String, Identifiable {
  case display, session
  var id: String { rawValue }
}

struct DesktopToolbar: View {
  @Binding var inputMode: RDPInputMode
  var sessionControlSupport: String?
  var connectionState: RDPConnectionState
  var touchTransport: RDPTouchTransport
  var viewerPixelSize: (width: Int, height: Int)?
  var onKeyboard: () -> Void
  var onDisconnect: () -> Void

  @State private var presentedDetail: NodeDetail?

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

      Button {
        presentedDetail = .display
      } label: {
        Label("Display", systemImage: "arrow.up.left.and.arrow.down.right")
      }
      .popover(item: displayDetailBinding) { _ in
        NodeDetailPopover(title: "Display") {
          if let viewerPixelSize {
            Text("\(viewerPixelSize.width)×\(viewerPixelSize.height) px")
              .font(GnomadTypography.plexMono(14))
          } else {
            Text("Not available yet.")
              .font(GnomadTypography.geist(14))
          }
        }
      }

      Button {
        presentedDetail = .session
      } label: {
        Label("Session", systemImage: "info.circle")
      }
      .popover(item: sessionDetailBinding) { _ in
        NodeDetailPopover(title: "Session") {
          Text(touchTransport.statusTitle(for: inputMode))
            .font(GnomadTypography.plexMono(14))
          Text(connectionState.title)
            .font(GnomadTypography.geist(13))
            .foregroundStyle(.secondary)
        }
      }

      SessionControlsView(sessionControlSupport: sessionControlSupport, onDisconnect: onDisconnect)
    }
    .labelStyle(.iconOnly)
    .buttonStyle(.borderedProminent)
    .tint(GnomadPalette.primary)
    .controlSize(.regular)
    .padding(12)
    .background(GnomadPalette.surface.opacity(0.7), in: Capsule())
    .background(.ultraThinMaterial, in: Capsule())
  }

  private var displayDetailBinding: Binding<NodeDetail?> {
    Binding(
      get: { presentedDetail == .display ? presentedDetail : nil },
      set: { presentedDetail = $0 }
    )
  }

  private var sessionDetailBinding: Binding<NodeDetail?> {
    Binding(
      get: { presentedDetail == .session ? presentedDetail : nil },
      set: { presentedDetail = $0 }
    )
  }
}

private struct NodeDetailPopover<Content: View>: View {
  var title: String
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .font(GnomadTypography.geist(13, weight: .semibold))
      content
    }
    .padding(14)
    .frame(minWidth: 180, alignment: .leading)
  }
}

private extension RDPConnectionState {
  var title: String {
    switch self {
    case .disconnected: "Disconnected"
    case .connecting: "Connecting…"
    case .connected: "Connected"
    case .reconnecting: "Reconnecting…"
    case .failed(let message): "Failed: \(message)"
    }
  }
}
