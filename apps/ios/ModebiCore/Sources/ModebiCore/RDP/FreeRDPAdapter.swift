import Foundation

public enum FreeRDPAdapterError: LocalizedError, Equatable {
  case engineUnavailable
  case nonLocalHostRequiresExplicitTrust(String)

  public var errorDescription: String? {
    switch self {
    case .engineUnavailable:
      "FreeRDP engine is not linked yet"
    case .nonLocalHostRequiresExplicitTrust(let host):
      "Refusing to launch RDP outside the local/VPN scope without explicit trust: \(host)"
    }
  }
}

@MainActor
public final class FreeRDPAdapter: RDPClient {
  public enum SessionEvent: Equatable {
    case connected
    case failed(message: String)
    case disconnected
  }
  public typealias SessionEventSink = @MainActor (SessionEvent) -> Void
  public typealias SessionLauncher = @MainActor (FreeRDPBookmarkDraft, @escaping SessionEventSink) async throws -> Void

  public typealias ResizeSink = @MainActor (Int, Int) -> Void
  public typealias ShortcutSink = @MainActor (RDPKeyboardShortcut) -> Void

  private var generation = 0
  private let certificatePolicy: FreeRDPBookmarkDraft.CertificatePolicy
  private let launchSession: SessionLauncher?
  private let dismissSession: (@MainActor () -> Void)?
  private let toggleKeyboardHandler: (@MainActor () -> Void)?
  private let sendShortcut: ShortcutSink?
  private let resizeSession: ResizeSink?
  private let configurePhoneDisplay: (@MainActor (Bool) -> Void)?

  /// Configures the next native session before `connect` invokes the bridge launcher.
  public func setPhoneDisplayModeForNextSession(_ enabled: Bool) {
    configurePhoneDisplay?(enabled)
  }

  public private(set) var state: RDPConnectionState = .disconnected {
    didSet { onStateChange?(state) }
  }
  public var onStateChange: (@MainActor (RDPConnectionState) -> Void)?
  public private(set) var lastBookmarkDraft: FreeRDPBookmarkDraft?
  /// Records the requested size and forwards it to the active bridge callback when
  /// supplied. Hosts in mirror mode may ignore the DISP monitor-layout request.
  public private(set) var requestedViewportSize: (width: Int, height: Int)?

  public init(
    certificatePolicy: FreeRDPBookmarkDraft.CertificatePolicy = .prompt,
    launchSession: SessionLauncher? = nil,
    dismissSession: (@MainActor () -> Void)? = nil,
    toggleKeyboard: (@MainActor () -> Void)? = nil,
    sendShortcut: ShortcutSink? = nil,
    resizeSession: ResizeSink? = nil,
    configurePhoneDisplay: (@MainActor (Bool) -> Void)? = nil
  ) {
    self.certificatePolicy = certificatePolicy
    self.launchSession = launchSession
    self.dismissSession = dismissSession
    self.toggleKeyboardHandler = toggleKeyboard
    self.sendShortcut = sendShortcut
    self.resizeSession = resizeSession
    self.configurePhoneDisplay = configurePhoneDisplay
  }

  public func connect(_ profile: RDPConnectionProfile, password: String) async throws {
    guard state != .connecting && state != .connected else { return }
    generation += 1
    let attempt = generation
    let draft = FreeRDPBookmarkDraft(
      profile: profile,
      password: password,
      certificatePolicy: certificatePolicy
    )
    lastBookmarkDraft = draft
    state = .connecting

    guard draft.isLocalNetworkOnly || certificatePolicy != .prompt else {
      let error = FreeRDPAdapterError.nonLocalHostRequiresExplicitTrust(profile.host)
      state = .failed(message: error.localizedDescription)
      throw error
    }

    guard let launchSession else {
      let error = FreeRDPAdapterError.engineUnavailable
      state = .failed(message: error.localizedDescription)
      throw error
    }

    do {
      try await launchSession(draft) { [weak self] event in
        guard let self, self.generation == attempt else { return }
        switch event {
        case .connected: self.state = .connected
        case .failed(let message): self.state = .failed(message: message)
        case .disconnected: self.state = .disconnected
        }
      }
    } catch {
      if generation == attempt { state = .failed(message: error.localizedDescription) }
      throw error
    }
  }

  public func disconnect() async {
    generation += 1
    state = .disconnected
    dismissSession?()
  }

  public func toggleKeyboard() async {
    guard state == .connected else { return }
    toggleKeyboardHandler?()
  }

  public func sendKeyboardShortcut(_ shortcut: RDPKeyboardShortcut) async {
    guard state == .connected else { return }
    // .custom(_:) has no defined transport yet; reserved for Task 2.5's shortcut composer.
    if case .custom = shortcut { return }
    sendShortcut?(shortcut)
  }

  public func resize(width: Int, height: Int) async {
    guard state == .connected else { return }
    requestedViewportSize = (width, height)
    resizeSession?(width, height)
  }
}
