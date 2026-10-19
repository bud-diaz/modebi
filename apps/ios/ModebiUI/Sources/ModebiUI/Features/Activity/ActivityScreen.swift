import ModebiCore
import SwiftUI

/// Activity (docs/gnomad-redesign-spec.md section 12.1): real local session
/// history only -- machine label, when, outcome, duration. No usage charts
/// or invented telemetry. Clearing needs explicit confirmation.
struct ActivityScreen: View {
  @Environment(ModebiAppState.self) private var appState
  @State private var isConfirmingClear = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        GnomadScreenHeader()
          .padding(.top, GnomadSpacing.s4)

        HStack(alignment: .firstTextBaseline) {
          GnomadEyebrow("Recent sessions")
          Spacer()
          if !appState.sessionHistory.isEmpty {
            Button("Clear") { isConfirmingClear = true }
              .font(GnomadTypography.bodyStrong)
              .foregroundStyle(GnomadPalette.textSecondary)
              .frame(minHeight: 44)
          }
        }
        .padding(.top, GnomadSpacing.s8)
        .padding(.bottom, GnomadSpacing.s3)

        if appState.sessionHistory.isEmpty {
          StatusIllustration(kind: .noHistory, mascotSize: 88)
            .frame(maxWidth: .infinity)
            .padding(.vertical, GnomadSpacing.s10)
        } else {
          LazyVStack(spacing: GnomadSpacing.s3) {
            ForEach(appState.sessionHistory) { entry in
              ActivityRow(entry: entry)
            }
          }
        }
      }
      .padding(.horizontal, GnomadSpacing.screenGutter)
      .padding(.bottom, GnomadSpacing.s8)
    }
    .scrollContentBackground(.hidden)
    .confirmationDialog("Clear session history?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
      Button("Clear history", role: .destructive) { appState.clearSessionHistory() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("This removes the list of recent sessions from this iPhone. Saved machines aren't affected.")
    }
  }
}

private struct ActivityRow: View {
  var entry: SessionHistoryEntry

  var body: some View {
    HStack(alignment: .center, spacing: GnomadSpacing.s3) {
      Image(systemName: icon)
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(tint)
        .frame(width: 34, height: 34)
        .background(GnomadPalette.surfaceDeep, in: RoundedRectangle(cornerRadius: GnomadRadius.chip, style: .continuous))
      VStack(alignment: .leading, spacing: 2) {
        Text(entry.machineLabel)
          .font(GnomadTypography.bodyStrong)
          .foregroundStyle(GnomadPalette.text)
          .lineLimit(1)
        Text(entry.startedAt, format: .dateTime.month(.abbreviated).day().hour().minute())
          .font(GnomadTypography.technical)
          .foregroundStyle(GnomadPalette.textMuted)
      }
      Spacer(minLength: 0)
      VStack(alignment: .trailing, spacing: 2) {
        Text(outcomeLabel)
          .font(GnomadTypography.caption)
          .foregroundStyle(GnomadPalette.textSecondary)
        if let duration = entry.duration {
          Text(Self.durationText(duration))
            .font(GnomadTypography.technical)
            .foregroundStyle(GnomadPalette.textMuted)
        }
      }
    }
    .padding(GnomadSpacing.s3)
    .gnomadCard()
    .accessibilityElement(children: .combine)
  }

  private var outcomeLabel: String {
    switch entry.outcome {
    case .connected: entry.endedAt == nil ? "Connected" : "Session ended"
    case .failed: "Couldn't connect"
    case .cancelled: "Cancelled"
    }
  }

  private var icon: String {
    switch entry.outcome {
    case .connected: "checkmark.circle"
    case .failed: "exclamationmark.circle"
    case .cancelled: "xmark.circle"
    }
  }

  private var tint: Color {
    switch entry.outcome {
    case .connected: GnomadPalette.success
    case .failed: GnomadPalette.danger
    case .cancelled: GnomadPalette.textMuted
    }
  }

  static func durationText(_ duration: TimeInterval) -> String {
    let formatter = DateComponentsFormatter()
    formatter.allowedUnits = duration >= 3600 ? [.hour, .minute] : [.minute, .second]
    formatter.unitsStyle = .abbreviated
    return formatter.string(from: duration) ?? ""
  }
}
