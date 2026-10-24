import Foundation
import Observation

/// Orchestrates a single terminal session: create it over `GnomadBridgeClient`,
/// attach `TerminalTransport`'s WebSocket, stream output in as plain text.
/// Deliberately minimal -- no ANSI/VT100 parsing, so interactive full-screen
/// programs will look garbled, but one-shot commands (`pwd`, `ls`,
/// `uname -a`) work fine. Matches the host's own single-session model: only
/// one `TerminalCoordinator` session can be live at a time per the host's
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
  public private(set) var output: String = ""

  @ObservationIgnored private let client: GnomadBridgeClient
  @ObservationIgnored private let transport: TerminalTransport
  @ObservationIgnored private let tokenStore: CompanionTokenStore
  @ObservationIgnored private var pendingControlSequence = ""

  private static let cursorPositionQuery = "\u{1B}[6n"
  private static let cursorPositionReply = "\u{1B}[1;1R"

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
    output = ""
    pendingControlSequence = ""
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
    output = ""
    pendingControlSequence = ""
  }

  private func receiveTerminalData(_ data: Data) {
    var text = pendingControlSequence + String(decoding: data, as: UTF8.self)
    pendingControlSequence = ""

    while let range = text.range(of: Self.cursorPositionQuery) {
      output += String(text[..<range.lowerBound])
      text.removeSubrange(..<range.upperBound)
      Task { [weak self] in
        guard let self else { return }
        try? await self.transport.send(Data(Self.cursorPositionReply.utf8))
      }
    }

    var retainedPrefix = ""
    for length in 1..<Self.cursorPositionQuery.count {
      let prefix = String(Self.cursorPositionQuery.prefix(length))
      if text.hasSuffix(prefix) {
        retainedPrefix = prefix
      }
    }
    if retainedPrefix.isEmpty {
      output += text
    } else {
      output += String(text.dropLast(retainedPrefix.count))
      pendingControlSequence = String(retainedPrefix)
    }
  }
}
