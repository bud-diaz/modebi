import ModebiCore
import SwiftUI

/// Renders `MachineAvailability` as a colored dot (+ optional label). The
/// only place `GnomadPalette.statusAvailable`/`.statusError` are used --
/// reserved strictly for semantic status, never decoration (section 3
/// usage rules).
public struct StatusBadge: View {
  public enum Style { case dotOnly, dotAndLabel }

  var availability: MachineAvailability
  var style: Style

  public init(_ availability: MachineAvailability, style: Style = .dotAndLabel) {
    self.availability = availability
    self.style = style
  }

  public var body: some View {
    HStack(spacing: 6) {
      Circle()
        .fill(color)
        .frame(width: 8, height: 8)
      if style == .dotAndLabel {
        Text(label)
          .font(GnomadTypography.plexMono(11, weight: .medium))
          .foregroundStyle(.secondary)
      }
    }
  }

  private var color: Color {
    switch availability {
    case .available: GnomadPalette.statusAvailable
    case .connecting: GnomadPalette.primary
    case .offline: GnomadPalette.statusError
    case .unknown: .gray
    }
  }

  private var label: String {
    switch availability {
    case .available: "Available"
    case .connecting: "Connecting…"
    case .offline: "Offline"
    case .unknown: "Unknown"
    }
  }
}
