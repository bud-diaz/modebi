import Foundation

/// Scripted `TerminalTransport` test double. `simulateReceive`/
/// `simulateClose` let a test drive the callbacks directly, since there's
/// no real socket to push bytes through.
public final class FakeTerminalTransport: TerminalTransport {
  public var onReceive: ((Data) -> Void)?
  public var onClose: ((Error?) -> Void)?

  public var failConnectWith: Error?
  public var failSendWith: Error?

  public private(set) var connectCallCount = 0
  public private(set) var sentData: [Data] = []
  public private(set) var disconnectCallCount = 0

  public init() {}

  public func connect(baseURL: URL, token: String, terminalSession: TerminalSession) async throws {
    connectCallCount += 1
    if let failConnectWith {
      throw failConnectWith
    }
  }

  public func send(_ data: Data) async throws {
    if let failSendWith {
      throw failSendWith
    }
    sentData.append(data)
  }

  public func disconnect() async {
    disconnectCallCount += 1
  }

  public func simulateReceive(_ data: Data) {
    onReceive?(data)
  }

  public func simulateClose(_ error: Error?) {
    onClose?(error)
  }
}
