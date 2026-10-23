import ModebiCore
import SwiftUI

/// Activity (docs/gnomad-redesign-spec.md section 12.1, corrected by
/// docs/gnomad-ubuntu-window-delta-spec.md): real local session history
/// only -- machine label, when, outcome, duration. No usage charts or
/// invented telemetry. Clearing needs explicit confirmation.
///
/// Renders as an unmistakable Ubuntu Terminal window: deep terminal
/// aubergine canvas, monospace throughout, each session a typed
/// `connect "<machine>"` command followed by its real output line.
/// Minimize/maximize are always inert; close clears history (with
/// confirmation) once there's something to clear.
struct ActivityScreen: View {
  @Environment(ModebiAppState.self) private var appState
  @State private var isConfirmingClear = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        GnomadScreenHeader()
          .padding(.top, GnomadSpacing.s4)

        GnomadWindow(
          title: "gnomad@iphone: ~/activity",
          style: .terminal,
          close: appState.sessionHistory.isEmpty
            ? .inert
            : .active(accessibilityLabel: "Clear recent activity", action: { isConfirmingClear = true }),
          closeIsDestructive: true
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

  @ViewBuilder
  private var terminalBody: some View {
    if appState.sessionHistory.isEmpty {
      emptyPrompt
    } else {
      LazyVStack(alignment: .leading, spacing: GnomadSpacing.s4) {
        ForEach(appState.sessionHistory) { entry in
          TerminalSessionLine(entry: entry)
        }
      }
    }
  }

  /// Keeps the terminal canvas rather than swapping in the mascot-led
  /// `StatusIllustration` -- a real prompt reads as a terminal even with no
  /// history; a big centered heading + mascot wouldn't.
  private var emptyPrompt: some View {
    VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
      terminalPrompt
      Text("No recent sessions yet.")
        .foregroundStyle(GnomadPalette.textMuted)
    }
    .font(GnomadTypography.plexMono(13, weight: .medium, relativeTo: .footnote))
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, GnomadSpacing.s8)
  }
}

private var terminalPrompt: Text {
  Text("gnomad@iphone").foregroundStyle(GnomadPalette.success)
    + Text(":~$").foregroundStyle(GnomadPalette.primary)
}

/// One session rendered as a typed command plus its real output,
/// terminal-style (spec's exact two-line shape):
/// ```
/// gnomad@iphone:~$ connect "Machine name"
/// → cancelled · Oct 20, 11:42 PM · 12s
/// ```
private struct TerminalSessionLine: View {
  var entry: SessionHistoryEntry

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      (terminalPrompt + Text(" connect \(quotedMachineLabel)").foregroundStyle(GnomadPalette.text))
        .font(GnomadTypography.plexMono(13, weight: .medium, relativeTo: .footnote))
        .lineLimit(1)
        .truncationMode(.middle)

      HStack(spacing: GnomadSpacing.s2) {
        Text("→")
          .foregroundStyle(GnomadPalette.textMuted)
        Text(outcomeLabel)
          .foregroundStyle(tint)
        Text("·")
          .foregroundStyle(GnomadPalette.textMuted)
        Text(entry.startedAt, format: .dateTime.month(.abbreviated).day().hour().minute())
          .foregroundStyle(GnomadPalette.textMuted)
        if let duration = entry.duration {
          Text("·")
            .foregroundStyle(GnomadPalette.textMuted)
          Text(Self.durationText(duration))
            .foregroundStyle(GnomadPalette.textMuted)
        }
      }
      .font(GnomadTypography.plexMono(12, weight: .regular, relativeTo: .caption))
    }
    .accessibilityElement(children: .combine)
  }

  /// Quoted and escaped so a machine name can never read as executable
  /// terminal syntax (spec: "never make a name look like executable
  /// terminal syntax").
  private var quotedMachineLabel: String {
    "\"\(entry.machineLabel.replacingOccurrences(of: "\"", with: "\\\""))\""
  }

  private var outcomeLabel: String {
    switch entry.outcome {
    case .connected: entry.endedAt == nil ? "connected" : "session ended"
    case .failed: "couldn’t connect"
    case .cancelled: "cancelled"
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

// MARK: - Preview fixtures

private let previewHistory: [SessionHistoryEntry] = {
  let machineID = UUID()
  let now = Date()
  return [
    SessionHistoryEntry(profileID: machineID, machineLabel: "t640", startedAt: now.addingTimeInterval(-300), endedAt: now.addingTimeInterval(-120), outcome: .connected),
    SessionHistoryEntry(profileID: machineID, machineLabel: "Garage Pi", startedAt: now.addingTimeInterval(-900), outcome: .failed),
    SessionHistoryEntry(profileID: machineID, machineLabel: "Office tower", startedAt: now.addingTimeInterval(-1800), outcome: .cancelled),
  ]
}()

#Preview("Required state 5: connected, failed, cancelled") {
  ScrollView {
    GnomadWindow(
      title: "gnomad@iphone: ~/activity",
      style: .terminal,
      close: .active(accessibilityLabel: "Clear recent activity", action: {}),
      closeIsDestructive: true
    ) {
      LazyVStack(alignment: .leading, spacing: GnomadSpacing.s4) {
        ForEach(previewHistory) { entry in
          TerminalSessionLine(entry: entry)
        }
      }
    }
    .padding()
  }
  .background(GnomadPalette.backgroundGradient)
}

#Preview("Required state 6: Activity empty") {
  GnomadWindow(title: "gnomad@iphone: ~/activity", style: .terminal) {
    VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
      terminalPrompt
      Text("No recent sessions yet.")
        .foregroundStyle(GnomadPalette.textMuted)
    }
    .font(GnomadTypography.plexMono(13, weight: .medium, relativeTo: .footnote))
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, GnomadSpacing.s8)
  }
  .padding()
  .background(GnomadPalette.backgroundGradient)
}
