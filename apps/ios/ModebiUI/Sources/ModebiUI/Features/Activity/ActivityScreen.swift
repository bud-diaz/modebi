import ModebiCore
import SwiftUI

/// Activity (docs/gnomad-redesign-spec.md section 12.1): real local session
/// history only -- machine label, when, outcome, duration. No usage charts
/// or invented telemetry. Clearing needs explicit confirmation.
///
/// Styled as an Ubuntu terminal window: each session reads as a typed
/// command followed by its output. The close dot takes over what used to be
/// a standalone "Clear" button; minimize/maximize stay inert.
struct ActivityScreen: View {
  @Environment(ModebiAppState.self) private var appState
  @State private var isConfirmingClear = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        GnomadScreenHeader()
          .padding(.top, GnomadSpacing.s4)

        GnomadWindowCard(
          title: "~/recent-sessions",
          titleFont: GnomadTypography.technical,
          close: appState.sessionHistory.isEmpty ? nil : { isConfirmingClear = true },
          minimize: nil,
          maximize: nil
        ) {
          terminalBody
        }
        .padding(.top, GnomadSpacing.s8)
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

  private var terminalBody: some View {
    Group {
      if appState.sessionHistory.isEmpty {
        StatusIllustration(kind: .noHistory, mascotSize: 88)
          .frame(maxWidth: .infinity)
          .padding(.vertical, GnomadSpacing.s10)
      } else {
        LazyVStack(alignment: .leading, spacing: GnomadSpacing.s4) {
          ForEach(appState.sessionHistory) { entry in
            TerminalSessionLine(entry: entry)
          }
        }
        .padding(GnomadSpacing.s4)
      }
    }
    .frame(maxWidth: .infinity)
    .background(GnomadPalette.black)
  }
}

/// One session rendered as a typed command plus its output, terminal-style.
private struct TerminalSessionLine: View {
  var entry: SessionHistoryEntry

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(alignment: .firstTextBaseline, spacing: GnomadSpacing.s2) {
        Text("$")
          .foregroundStyle(GnomadPalette.primary)
        Text("gnomad connect \(entry.machineLabel)")
          .foregroundStyle(GnomadPalette.text)
          .lineLimit(1)
          .truncationMode(.middle)
        Spacer(minLength: GnomadSpacing.s2)
        Text(entry.startedAt, format: .dateTime.month(.abbreviated).day().hour().minute())
          .foregroundStyle(GnomadPalette.textMuted)
      }
      .font(GnomadTypography.plexMono(13, weight: .medium, relativeTo: .footnote))

      HStack(spacing: GnomadSpacing.s2) {
        Text(outcomeLabel)
          .foregroundStyle(tint)
        if let duration = entry.duration {
          Text("· \(Self.durationText(duration))")
            .foregroundStyle(GnomadPalette.textMuted)
        }
      }
      .font(GnomadTypography.plexMono(12, weight: .regular, relativeTo: .caption))
      .padding(.leading, GnomadSpacing.s4)
    }
    .accessibilityElement(children: .combine)
  }

  private var outcomeLabel: String {
    switch entry.outcome {
    case .connected: entry.endedAt == nil ? "Connected" : "Session ended"
    case .failed: "Couldn't connect"
    case .cancelled: "Cancelled"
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
