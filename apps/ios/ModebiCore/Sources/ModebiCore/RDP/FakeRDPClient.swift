import Foundation

public enum FakeRDPClientError: LocalizedError {
  case requestedFailure

  public var errorDescription: String? {
    switch self {
    case .requestedFailure: "Fake RDP connection failed"
    }
  }
}

public final class FakeRDPClient: RDPClient {
  public private(set) var state: RDPConnectionState = .disconnected
  public private(set) var sentShortcuts: [RDPKeyboardShortcut] = []
  public private(set) var requestedSize: (width: Int, height: Int)?
  public var failNextConnect = false

  public init() {}

  public func connect(_ profile: RDPConnectionProfile, password: String) async throws {
    if failNextConnect {
      failNextConnect = false
      state = .failed(message: FakeRDPClientError.requestedFailure.localizedDescription)
      throw FakeRDPClientError.requestedFailure
    }

    state = .connected
  }

  public func disconnect() async {
    state = .disconnected
  }

  public func sendKeyboardShortcut(_ shortcut: RDPKeyboardShortcut) async {
    sentShortcuts.append(shortcut)
  }

  public func resize(width: Int, height: Int) async {
    requestedSize = (width, height)
  }
}
