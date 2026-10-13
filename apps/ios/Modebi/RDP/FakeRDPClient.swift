import Foundation

enum FakeRDPClientError: LocalizedError {
  case requestedFailure

  var errorDescription: String? {
    switch self {
    case .requestedFailure: "Fake RDP connection failed"
    }
  }
}

final class FakeRDPClient: RDPClient {
  private(set) var state: RDPConnectionState = .disconnected
  private(set) var sentShortcuts: [RDPKeyboardShortcut] = []
  private(set) var requestedSize: (width: Int, height: Int)?
  var failNextConnect = false

  func connect(_ profile: RDPConnectionProfile, password: String) async throws {
    if failNextConnect {
      failNextConnect = false
      state = .failed(message: FakeRDPClientError.requestedFailure.localizedDescription)
      throw FakeRDPClientError.requestedFailure
    }

    state = .connected
  }

  func disconnect() async {
    state = .disconnected
  }

  func sendKeyboardShortcut(_ shortcut: RDPKeyboardShortcut) async {
    sentShortcuts.append(shortcut)
  }

  func resize(width: Int, height: Int) async {
    requestedSize = (width, height)
  }
}
