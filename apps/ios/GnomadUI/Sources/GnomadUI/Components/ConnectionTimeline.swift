import SwiftUI

/// Vertical stage timeline (spec 8.1): 14pt dots -- tangerine fill when
/// active, lavender ring when pending, filled lavender + check when done --
/// joined by a 1.5pt muted lavender connector, monospace uppercase labels.
struct ConnectionTimeline: View {
  var flow: ConnectionFlow

  private let rowHeight: CGFloat = 46

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(flow.steps.enumerated()), id: \.offset) { index, step in
        row(step, isLast: index == flow.steps.count - 1)
      }
    }
    .frame(maxWidth: 300, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(ConnectionStageCopy.announcement(for: flow))
  }

  private func row(_ step: ConnectionFlow.Step, isLast: Bool) -> some View {
    let state = flow.state(of: step)
    return HStack(alignment: .top, spacing: GnomadSpacing.s4) {
      ZStack(alignment: .top) {
        if !isLast {
          Rectangle()
            .fill(GnomadPalette.secondary.opacity(0.35))
            .frame(width: 1.5, height: rowHeight)
            .offset(y: 7)
        }
        dot(state)
      }
      .frame(width: 14)

      Text(ConnectionStageCopy.timelineLabel(for: step, hostName: flow.hostName, viaFallback: flow.connectedVia == .tailscale))
        .textCase(.uppercase)
        .font(GnomadTypography.plexMono(state == .active ? 12 : 11, weight: .semibold, relativeTo: .caption))
        .tracking(GnomadTypography.statusTracking)
        .foregroundStyle(labelColor(state))
        .strikethrough(state == .skipped, color: GnomadPalette.textMuted.opacity(0.6))
        .lineLimit(2)
        .offset(y: -1)
    }
    .frame(height: isLast ? nil : rowHeight, alignment: .top)
  }

  @ViewBuilder
  private func dot(_ state: ConnectionFlow.StepState) -> some View {
    switch state {
    case .active:
      Circle().fill(GnomadPalette.primary).frame(width: 14, height: 14)
    case .done:
      Circle().fill(GnomadPalette.secondary)
        .frame(width: 14, height: 14)
        .overlay {
          Image(systemName: "checkmark")
            .font(.system(size: 7, weight: .black))
            .foregroundStyle(GnomadPalette.bg)
        }
    case .pending, .skipped:
      Circle()
        .strokeBorder(GnomadPalette.secondary.opacity(state == .skipped ? 0.35 : 0.8), lineWidth: 1.5)
        .background(Circle().fill(GnomadPalette.bg))
        .frame(width: 14, height: 14)
    }
  }

  private func labelColor(_ state: ConnectionFlow.StepState) -> Color {
    switch state {
    case .active: GnomadPalette.primary
    case .done: GnomadPalette.textSecondary
    case .pending: GnomadPalette.textMuted
    case .skipped: GnomadPalette.textMuted.opacity(0.6)
    }
  }
}
