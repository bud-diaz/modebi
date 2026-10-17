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
  @ObservationIgnored private let rdpClient: RDPClient
  @ObservationIgnored private let nativePhoneDisplaySupported: Bool

  public var phoneDisplayAvailable: Bool {
    nativePhoneDisplaySupported && companionCoordinator.isPaired && companionCoordinator.capabilities?.displayMode == "supported"
  }

  public var phoneDisplayEnabled: Bool {
    phoneDisplayAvailable && hostProfile?.phoneDisplayEnabled == true
  }

  public func setPhoneDisplayEnabled(_ enabled: Bool) throws {
    guard phoneDisplayAvailable, var profile = hostProfile else { return }
    profile.phoneDisplayEnabled = enabled
    try hostProfileStore.save(profile)
    hostProfile = profile
  }

  /// This is the only user-connect entry point: finish the host restart before
  /// launching RDP. A missing companion remains the existing mirror connection.
  public func connect(_ profile: RDPConnectionProfile, password: String) async {
    var target = profile
    let matchingHost = hostProfile?.host.caseInsensitiveCompare(profile.host) == .orderedSame
    var phone = false
    if matchingHost, let hostProfile {
      if phoneDisplayEnabled {
        phone = await companionCoordinator.prepareDisplay(for: hostProfile, phone: true)
      } else {
        _ = await companionCoordinator.prepareDisplay(for: hostProfile, phone: false)
      }
    }
    if phone {
      // Zero asks the native bridge to resolve the actual device nativeBounds.
      target.preferredWidth = 0
      target.preferredHeight = 0
    }
    (rdpClient as? FreeRDPAdapter)?.setPhoneDisplayModeForNextSession(phone)
    await connectionCoordinator.connect(target, password: password)
  }

  public func endSession() async {
    await connectionCoordinator.forceDisconnect()
    if let hostProfile { await companionCoordinator.endDisplay(for: hostProfile) }
  }

  public init(
    client: RDPClient,
    nativePhoneDisplaySupported: Bool = true,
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
    self.rdpClient = client
    self.nativePhoneDisplaySupported = nativePhoneDisplaySupported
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
    let profile = RDPConnectionProfile(savedHost: hostProfile)
    await connect(profile, password: password)
  }
}
