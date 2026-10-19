import ModebiCore
import SwiftUI

/// Persistent status strip docked above the app grid: which host is saved
/// and the live RDP connection state, tappable to jump to Desktop.
struct HomeDockView: View {
  var hostProfile: HostProfile?
  var connectionState: RDPConnectionState
  var onTap: () -> Void

  var body: some View {
    Button(action: onTap) {
      HStack(spacing: 12) {
        Circle()
          .fill(statusColor)
          .frame(width: 10, height: 10)
        VStack(alignment: .leading, spacing: 2) {
          Text(hostProfile?.displayName ?? "No host saved")
            .font(GnomadTypography.geist(15, weight: .semibold))
          Text(statusText)
            .font(GnomadTypography.plexMono(12))
            .foregroundStyle(.secondary)
        }
        Spacer()
        Image(systemName: "chevron.right")
          .foregroundStyle(.secondary)
      }
      .padding(GnomadSpacing.medium)
      .gnomadCardBackground()
    }
    .buttonStyle(PressScaleButtonStyle())
  }

  private var statusColor: Color {
    switch connectionState {
    case .connected: GnomadPalette.statusAvailable
    case .connecting, .reconnecting: GnomadPalette.primary
    case .disconnected: .gray
    case .failed: GnomadPalette.statusError
    }
  }

  private var statusText: String {
    switch connectionState {
    case .disconnected: "Not connected"
    case .connecting: "Connecting…"
    case .connected: "Connected"
    case .reconnecting: "Reconnecting…"
    case .failed(let message): "Failed: \(message)"
    }
  }
}
