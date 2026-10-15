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
  public private(set) var requestedViewportSize: (width: Int, height: Int)?
  public private(set) var keyboardToggleCount = 0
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

  public func toggleKeyboard() async {
    guard state == .connected else { return }
    keyboardToggleCount += 1
  }

  public func sendKeyboardShortcut(_ shortcut: RDPKeyboardShortcut) async {
    guard state == .connected else { return }
    sentShortcuts.append(shortcut)
  }

  public func resize(width: Int, height: Int) async {
    guard state == .connected else { return }
    requestedViewportSize = (width, height)
  }
}
