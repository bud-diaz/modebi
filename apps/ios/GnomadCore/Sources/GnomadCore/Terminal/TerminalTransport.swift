import Foundation

/// Live byte stream over the terminal WebSocket (`/v1/terminal/sessions/
/// {id}/stream`), separate from `GnomadBridgeClient` because it's a
/// persistent connection, not a request/response call. `@MainActor` like
/// `RDPClient`, so `TerminalCoordinator` can mutate its own state directly
/// from the callbacks without an extra actor hop.
@MainActor
public protocol TerminalTransport: AnyObject {
  var onReceive: ((Data) -> Void)? { get set }
  var onClose: ((Error?) -> Void)? { get set }

  func connect(baseURL: URL, token: String, terminalSession: TerminalSession) async throws
  func send(_ data: Data) async throws
  func disconnect() async
}
