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

  @ObservationIgnored private let hostProfileStore: HostProfileStore
  @ObservationIgnored private let credentialStore: KeychainCredentialStore

  public init(
    client: RDPClient,
    hostProfileStore: HostProfileStore = HostProfileStore(),
    credentialStore: KeychainCredentialStore = KeychainCredentialStore(access: SecurityKeychainAccess()),
    companionCoordinator: CompanionCoordinator = CompanionCoordinator(
      client: URLSessionModebiBridgeClient(),
      tokenStore: CompanionTokenStore(access: SecurityKeychainAccess())
    )
  ) {
    self.connectionCoordinator = ConnectionCoordinator(client: client)
    self.companionCoordinator = companionCoordinator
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
}
