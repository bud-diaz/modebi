import ModebiCore
import SwiftUI

public enum ModebiTab: Hashable {
  case home
  case desktop
  case settings
}

@Observable
@MainActor
public final class ModebiAppState {
  public var selectedTab: ModebiTab = .home
  public var rdpState: RDPConnectionState = .disconnected
  public var inputMode: InputMode = .directTouch
  public var hostProfile: HostProfile?
  public let connectionCoordinator: ConnectionCoordinator
  public let companionCoordinator: CompanionCoordinator
  public let filesCoordinator: FilesCoordinator
  public let terminalCoordinator: TerminalCoordinator

  @ObservationIgnored private let hostProfileStore: HostProfileStore
  @ObservationIgnored private let credentialStore: KeychainCredentialStore

  public init(
    client: RDPClient,
    hostProfileStore: HostProfileStore = HostProfileStore(),
    credentialStore: KeychainCredentialStore = KeychainCredentialStore(access: SecurityKeychainAccess()),
    companionCoordinator: CompanionCoordinator = CompanionCoordinator(
      client: URLSessionModebiBridgeClient(),
      tokenStore: CompanionTokenStore(access: SecurityKeychainAccess())
    ),
    filesCoordinator: FilesCoordinator = FilesCoordinator(
      client: URLSessionModebiBridgeClient(),
      tokenStore: CompanionTokenStore(access: SecurityKeychainAccess())
    ),
    terminalCoordinator: TerminalCoordinator = TerminalCoordinator(
      client: URLSessionModebiBridgeClient(),
      transport: URLSessionTerminalTransport(),
      tokenStore: CompanionTokenStore(access: SecurityKeychainAccess())
    )
  ) {
    self.connectionCoordinator = ConnectionCoordinator(client: client)
    self.companionCoordinator = companionCoordinator
    self.filesCoordinator = filesCoordinator
    self.terminalCoordinator = terminalCoordinator
    self.hostProfileStore = hostProfileStore
    self.credentialStore = credentialStore
    self.hostProfile = try? hostProfileStore.load()
    if let hostProfile {
      companionCoordinator.restoreSavedPairing(for: hostProfile)
    }
  }

  /// Saves the single MVP host profile and its password, replacing whatever
  /// was saved before. Throws `HostProfileStoreError` for an invalid
  /// host/port and whatever `KeychainCredentialStore` throws for a Keychain
  /// failure; callers should surface both as an inline error, not crash.
  public func completeOnboarding(profile: HostProfile, password: String) throws {
    let previousID = hostProfile?.id
    try hostProfileStore.save(profile)
    try credentialStore.replaceProfile(oldID: previousID, newID: profile.id, password: password)
    hostProfile = profile
  }

  /// Launching a host app switches to the Desktop tab (Task 4.3), but that
  /// tab only shows anything live if RDP is already connected -- otherwise
  /// it's just the manual connect form, discovered by testing the real
  /// flow on a device rather than assumed. Silently does nothing if
  /// already connected/connecting, or if there's no saved password to
  /// connect with.
  public func connectToSavedHostIfNeeded() async {
    guard let hostProfile else { return }
    let state = connectionCoordinator.state
    guard state != .connected, state != .connecting else { return }
    guard let password = try? credentialStore.readPassword(for: hostProfile.id) else { return }
    let profile = RDPConnectionProfile(
      host: hostProfile.host,
      port: hostProfile.rdpPort,
      username: hostProfile.username,
      displayName: hostProfile.displayName,
      security: hostProfile.security
    )
    await connectionCoordinator.connect(profile, password: password)
  }
}
