import GnomadCore
import SwiftUI

/// Machine availability as dot + text (spec 7.3, 15: never color alone).
/// `success`/`danger` are reserved for semantic status, never decoration.
public struct ConnectionStatusBadge: View {
  var availability: MachineAvailability
  var isChecking: Bool

  public init(_ availability: MachineAvailability, isChecking: Bool = false) {
    self.availability = availability
    self.isChecking = isChecking
  }

  public var body: some View {
    HStack(spacing: 6) {
      Circle()
        .fill(color)
        .frame(width: 8, height: 8)
      Text(label)
        .font(GnomadTypography.caption)
        .foregroundStyle(GnomadPalette.textSecondary)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Status: \(label)")
  }

  private var showsChecking: Bool {
    isChecking && availability == .unknown
  }

  private var color: Color {
    if showsChecking { return GnomadPalette.textMuted }
    switch availability {
    case .available: return GnomadPalette.success
    case .connecting: return GnomadPalette.primary
    case .offline: return GnomadPalette.danger
    case .unknown: return GnomadPalette.textMuted
    }
  }

  var label: String {
    if showsChecking { return "Checking…" }
    switch availability {
    case .available: return "Available"
    case .connecting: return "Connecting…"
    case .offline: return "Offline"
    // Spec 7.3: an inconclusive probe is not "Offline".
    case .unknown: return "Status unknown"
    }
  }
}
