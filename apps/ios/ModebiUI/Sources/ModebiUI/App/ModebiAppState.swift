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
  /// Companion pairing/discovery (Phase 3/4) isn't wired yet; these stay at
  /// their MVP defaults until Task 4.3 feeds them real data.
  public var isCompanionPaired: Bool = false
  public var hostApps: [HostApp] = []
  public let connectionCoordinator: ConnectionCoordinator

  @ObservationIgnored private let hostProfileStore: HostProfileStore
  @ObservationIgnored private let credentialStore: KeychainCredentialStore

  public init(
    client: RDPClient,
    hostProfileStore: HostProfileStore = HostProfileStore(),
    credentialStore: KeychainCredentialStore = KeychainCredentialStore(access: SecurityKeychainAccess())
  ) {
    self.connectionCoordinator = ConnectionCoordinator(client: client)
    self.hostProfileStore = hostProfileStore
    self.credentialStore = credentialStore
    self.hostProfile = try? hostProfileStore.load()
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
