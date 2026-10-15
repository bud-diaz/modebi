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

  private var generation = 0
  private let certificatePolicy: FreeRDPBookmarkDraft.CertificatePolicy
  private let launchSession: SessionLauncher?
  private let dismissSession: (@MainActor () -> Void)?

  public private(set) var state: RDPConnectionState = .disconnected {
    didSet { onStateChange?(state) }
  }
  public var onStateChange: (@MainActor (RDPConnectionState) -> Void)?
  public private(set) var lastBookmarkDraft: FreeRDPBookmarkDraft?
  public private(set) var requestedSize: (width: Int, height: Int)?
  public private(set) var pendingShortcuts: [RDPKeyboardShortcut] = []

  public init(
    certificatePolicy: FreeRDPBookmarkDraft.CertificatePolicy = .prompt,
    launchSession: SessionLauncher? = nil,
    dismissSession: (@MainActor () -> Void)? = nil
  ) {
    self.certificatePolicy = certificatePolicy
    self.launchSession = launchSession
    self.dismissSession = dismissSession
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
  }

  public func sendKeyboardShortcut(_ shortcut: RDPKeyboardShortcut) async {
    pendingShortcuts.append(shortcut)
  }

  public func resize(width: Int, height: Int) async {
    requestedSize = (width, height)
  }
}
