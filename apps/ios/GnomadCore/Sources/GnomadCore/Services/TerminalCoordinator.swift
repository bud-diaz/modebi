import Foundation
import Observation

/// Orchestrates a single terminal session: create it over `GnomadBridgeClient`,
/// attach `TerminalTransport`'s WebSocket, and feed the raw byte stream
/// through a `TerminalEmulator` so interactive full-screen programs (and
/// plain one-shot commands) render correctly instead of as literal escape
/// bytes. Matches the host's own single-session model: only one
/// `TerminalCoordinator` session can be live at a time per the host's
/// `TerminalManager`.
@Observable
@MainActor
public final class TerminalCoordinator {
  public enum ConnectionState: Equatable {
    case idle
    case connecting
    case connected
    case failed(String)
  }

  public private(set) var state: ConnectionState = .idle
  public private(set) var screen = TerminalScreenBuffer()

  @ObservationIgnored private let client: GnomadBridgeClient
  @ObservationIgnored private let transport: TerminalTransport
  @ObservationIgnored private let tokenStore: CompanionTokenStore
  @ObservationIgnored private let emulator = TerminalEmulator()

  public init(client: GnomadBridgeClient, transport: TerminalTransport, tokenStore: CompanionTokenStore) {
    self.client = client
    self.transport = transport
    self.tokenStore = tokenStore
    transport.onReceive = { [weak self] data in
      self?.receiveTerminalData(data)
    }
    transport.onClose = { [weak self] error in
      guard let self else { return }
      if let error {
        self.state = .failed(GnomadBridgeError.wrapping(error).userMessage)
      } else if self.state == .connected {
        self.state = .idle
      }
    }
  }

  /// `acknowledgeHostControl` must already be `true` by the time this is
  /// called -- `TerminalView` is responsible for showing the host-control
  /// warning and getting the user's explicit tap first; this just refuses
  /// to start without it, mirroring `TerminalError::WarningRequired` on
  /// the host.
  public func start(host profile: HostProfile, acknowledgeHostControl: Bool) async {
    guard acknowledgeHostControl else {
      state = .failed("You must acknowledge the host-control warning first.")
      return
    }
    guard state != .connecting, state != .connected else { return }
    guard let baseURL = profile.companionBaseURL,
          let token = try? tokenStore.readToken(for: profile.id)
    else {
      state = .failed("Not paired with a companion host.")
      return
    }
    state = .connecting
    emulator.reset()
    screen = emulator.screen
    do {
      let session = try await client.createTerminalSession(
        baseURL: baseURL, token: token, acknowledgeHostControl: true
      )
      try await transport.connect(baseURL: baseURL, token: token, terminalSession: session)
      state = .connected
    } catch {
      state = .failed(GnomadBridgeError.wrapping(error).userMessage)
    }
  }

  public func send(_ command: String) async {
    guard state == .connected else { return }
    do {
      try await transport.send(Data((command + "\n").utf8))
    } catch {
      state = .failed(GnomadBridgeError.wrapping(error).userMessage)
    }
  }

  public func stop() async {
    await transport.disconnect()
    state = .idle
    emulator.reset()
    screen = emulator.screen
  }

  /// Sends raw bytes with no injected newline -- plumbing for a future
  /// per-keystroke input upgrade (arrows, Ctrl+C, etc.); `send(_:)` above
  /// remains the line-buffered path `TerminalView` uses today.
  public func sendRaw(_ data: Data) async {
    guard state == .connected else { return }
    do {
      try await transport.send(data)
    } catch {
      state = .failed(GnomadBridgeError.wrapping(error).userMessage)
    }
  }

  private func receiveTerminalData(_ data: Data) {
    let replies = emulator.feed(data)
    screen = emulator.screen
    for reply in replies {
      Task { [weak self] in
        try? await self?.transport.send(reply)
      }
    }
  }
}
