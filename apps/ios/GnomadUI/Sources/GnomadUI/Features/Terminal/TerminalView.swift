import GnomadCore
import SwiftUI

/// Minimal terminal: a fixed-grid `TerminalScreenView` + one line-buffered
/// command input (no live per-keystroke passthrough yet -- see
/// `TerminalCoordinator.sendRaw(_:)`'s doc comment). Shows the host-control
/// warning once per presentation before connecting, matching
/// `docs/security.md`'s requirement that the client acknowledge it before
/// the host will create a session.
struct TerminalView: View {
  @Environment(GnomadAppState.self) private var appState
  @Environment(\.dismiss) private var dismiss

  @State private var hasAcknowledgedWarning = false
  @State private var command = ""

  var body: some View {
    NavigationStack {
      Group {
        if hasAcknowledgedWarning {
          terminalBody
        } else {
          warningBody
        }
      }
      .navigationTitle("Terminal")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
    }
    .onDisappear {
      Task { await appState.terminalCoordinator.stop() }
    }
  }

  private var warningBody: some View {
    VStack(spacing: 16) {
      Image(systemName: "exclamationmark.triangle.fill")
        .font(.system(size: 40))
        .foregroundStyle(.orange)
      Text("This controls your host's shell")
        .font(.headline)
      Text(
        appState.hostProfile?.hostPlatform == .windows
          ? "Commands run here execute directly on your Windows host with your " +
            "user's permissions. Only continue if you trust this connection."
          : "Commands run here execute directly on your Ubuntu host with your " +
            "user's permissions. Only continue if you trust this connection."
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.center)
      .padding(.horizontal)
      Button("Continue") {
        hasAcknowledgedWarning = true
        startSession()
      }
      .buttonStyle(.borderedProminent)
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var terminalBody: some View {
    VStack(spacing: 0) {
      ScrollView([.horizontal, .vertical]) {
        TerminalScreenView(screen: appState.terminalCoordinator.screen)
          .padding()
      }

      statusLine

      Divider()

      HStack {
        TextField("command", text: $command)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .font(.system(.body, design: .monospaced))
          .onSubmit(sendCommand)
        Button("Send", action: sendCommand)
          .disabled(
            command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || appState.terminalCoordinator.state != .connected
          )
      }
      .padding()
    }
  }

  @ViewBuilder
  private var statusLine: some View {
    switch appState.terminalCoordinator.state {
    case .idle, .connected:
      EmptyView()
    case .connecting:
      Label("Connecting...", systemImage: "hourglass")
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal)
    case .failed(let message):
      Label(message, systemImage: "exclamationmark.triangle.fill")
        .font(.caption)
        .foregroundStyle(.red)
        .padding(.horizontal)
    }
  }

  private func startSession() {
    guard let profile = appState.hostProfile else { return }
    Task {
      await appState.terminalCoordinator.start(host: profile, acknowledgeHostControl: true)
    }
  }

  private func sendCommand() {
    let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    command = ""
    Task {
      await appState.terminalCoordinator.send(trimmed)
    }
  }
}
