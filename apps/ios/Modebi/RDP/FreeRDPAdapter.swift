import Foundation

enum FreeRDPAdapterError: LocalizedError, Equatable {
  case engineUnavailable
  case nonLocalHostRequiresExplicitTrust(String)

  var errorDescription: String? {
    switch self {
    case .engineUnavailable:
      "FreeRDP engine is not linked yet"
    case .nonLocalHostRequiresExplicitTrust(let host):
      "Refusing to launch RDP outside the local/VPN scope without explicit trust: \(host)"
    }
  }
}

@MainActor
final class FreeRDPAdapter: RDPClient {
  typealias SessionLauncher = @MainActor (FreeRDPBookmarkDraft) async throws -> Void

  private let certificatePolicy: FreeRDPBookmarkDraft.CertificatePolicy
  private let launchSession: SessionLauncher?

  private(set) var state: RDPConnectionState = .disconnected
  private(set) var lastBookmarkDraft: FreeRDPBookmarkDraft?
  private(set) var requestedSize: (width: Int, height: Int)?
  private(set) var pendingShortcuts: [RDPKeyboardShortcut] = []

  init(
    certificatePolicy: FreeRDPBookmarkDraft.CertificatePolicy = .prompt,
    launchSession: SessionLauncher? = nil
  ) {
    self.certificatePolicy = certificatePolicy
    self.launchSession = launchSession
  }

  func connect(_ profile: RDPConnectionProfile, password: String) async throws {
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

    try await launchSession(draft)
    state = .connected
  }

  func disconnect() async {
    state = .disconnected
  }

  func sendKeyboardShortcut(_ shortcut: RDPKeyboardShortcut) async {
    pendingShortcuts.append(shortcut)
  }

  func resize(width: Int, height: Int) async {
    requestedSize = (width, height)
  }
}
