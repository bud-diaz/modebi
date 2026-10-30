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

  /// A custom shortcut's command, sent automatically the moment the
  /// session connects. `nil` for an ordinary, manually-typed session.
  var autoRunCommand: String? = nil

  @State private var hasAcknowledgedWarning = false
  @State private var command = ""
  @State private var hasAutoRun = false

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
    .onChange(of: appState.terminalCoordinator.state) { _, newState in
      guard newState == .connected, let autoRunCommand, !hasAutoRun else { return }
      hasAutoRun = true
      Task { await appState.terminalCoordinator.send(autoRunCommand) }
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

  private var username: String {
    let name = appState.hostProfile?.username ?? ""
    return name.isEmpty ? "gnomad" : name
  }

  private var sanitizedHost: String {
    ConnectionFlow.sanitizedHostName(appState.hostProfile?.displayName ?? "")
  }

  private static let bottomAnchorID = "terminal-bottom"

  private var terminalBody: some View {
    GnomadWindow(title: "\(username)@\(sanitizedHost): ~", style: .terminal) {
      VStack(spacing: 0) {
        ScrollViewReader { proxy in
          ScrollView([.horizontal, .vertical]) {
            VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
              if appState.terminalCoordinator.state != .connected {
                TerminalBootBanner()
              }
              // The grid draws its own scrollback above the live rows
              // (`TerminalScreenView`), so new output just grows this one
              // view -- scrolling to this trailing anchor always reaches
              // the live cursor, with everything above it still reachable
              // by scrolling up.
              TerminalScreenView(screen: appState.terminalCoordinator.screen)
              Color.clear.frame(height: 1).id(Self.bottomAnchorID)
            }
          }
          .onChange(of: appState.terminalCoordinator.screen) { _, _ in
            proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
          }
          .onAppear {
            proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
          }
        }

        statusLine

        promptInput
      }
    }
    .padding(GnomadSpacing.screenGutter)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(GnomadPalette.bg)
  }

  private var promptInput: some View {
    HStack(spacing: GnomadSpacing.s2) {
      (Text("\(username)@\(sanitizedHost)").foregroundStyle(GnomadPalette.success)
        + Text(":~$ ").foregroundStyle(GnomadPalette.primary))
        .font(GnomadTypography.plexMonoFixed(13, weight: .medium))
      TextField("", text: $command)
        .font(GnomadTypography.plexMonoFixed(13, weight: .medium))
        .foregroundStyle(GnomadPalette.text)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .submitLabel(.send)
        .onSubmit(sendCommand)
      Button(action: sendCommand) {
        Image(systemName: "arrow.up.circle.fill")
          .foregroundStyle(GnomadPalette.primary)
      }
      .disabled(
        command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          || appState.terminalCoordinator.state != .connected
      )
    }
    .padding(GnomadSpacing.s3)
  }

  @ViewBuilder
  private var statusLine: some View {
    switch appState.terminalCoordinator.state {
    case .idle, .connected:
      EmptyView()
    case .connecting:
      Label("Connecting...", systemImage: "hourglass")
        .font(GnomadTypography.plexMono(12, relativeTo: .caption))
        .foregroundStyle(GnomadPalette.textMuted)
        .padding(.horizontal, GnomadSpacing.s3)
    case .failed(let message):
      Label(message, systemImage: "exclamationmark.triangle.fill")
        .font(GnomadTypography.plexMono(12, relativeTo: .caption))
        .foregroundStyle(GnomadPalette.danger)
        .padding(.horizontal, GnomadSpacing.s3)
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
