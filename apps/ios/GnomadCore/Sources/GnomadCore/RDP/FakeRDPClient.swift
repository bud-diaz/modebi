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
  public private(set) var inputMode: RDPInputMode = .directTouch
  public private(set) var touchTransport: RDPTouchTransport = .negotiating
  /// What `connect()` sets `touchTransport` to once it succeeds, simulating a
  /// server that negotiates native RDPEI by default. Override with
  /// `simulateTouchTransport(_:)` to exercise the fallback/unavailable paths.
  public var touchTransportOnConnect: RDPTouchTransport = .nativeRDPEI(version: 1, features: 0)
  public private(set) var inputModeChangesWhileConnected: [RDPInputMode] = []
  public private(set) var secureDesktopActiveReports: [Bool] = []

  public init() {}

  public func connect(_ profile: RDPConnectionProfile, password: String) async throws {
    if failNextConnect {
      failNextConnect = false
      state = .failed(message: FakeRDPClientError.requestedFailure.localizedDescription)
      touchTransport = .negotiating
      throw FakeRDPClientError.requestedFailure
    }

    state = .connected
    touchTransport = touchTransportOnConnect
  }

  public func disconnect() async {
    state = .disconnected
    touchTransport = .negotiating
  }

  public func setInputMode(_ mode: RDPInputMode) async {
    inputMode = mode
    if state == .connected {
      inputModeChangesWhileConnected.append(mode)
    }
  }

  /// Test helper: simulates the native bridge reporting a capability
  /// transition for the active session, mirroring
  /// `FreeRDPAdapter.SessionEvent.touchTransport(_:)`.
  public func simulateTouchTransport(_ transport: RDPTouchTransport) {
    touchTransport = transport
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

  public func setSecureDesktopActive(_ active: Bool) async {
    guard state == .connected else { return }
    secureDesktopActiveReports.append(active)
  }
}
