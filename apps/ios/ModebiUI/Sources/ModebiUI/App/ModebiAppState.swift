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
  public var hostProfile: HostProfile?
  public private(set) var savedProfiles: [HostProfile] = []
  /// Reachability of every *saved* profile, keyed by id -- a bare TCP probe,
  /// never a real RDP handshake (see `HostReachabilityProbe`). The active
  /// profile's row should prefer `connectionCoordinator.state` instead;
  /// this dict only covers hosts nobody is currently connected to.
  public private(set) var reachability: [UUID: MachineAvailability] = [:]
  public let connectionCoordinator: ConnectionCoordinator
  public let companionCoordinator: CompanionCoordinator
  public let filesCoordinator: FilesCoordinator
  public let terminalCoordinator: TerminalCoordinator

  @ObservationIgnored private let hostProfileStore: HostProfileStore
  @ObservationIgnored private let credentialStore: KeychainCredentialStore
  @ObservationIgnored private let rdpClient: RDPClient
  @ObservationIgnored private let nativePhoneDisplaySupported: Bool
  @ObservationIgnored private let reachabilityProbe = HostReachabilityProbe()

  public var phoneDisplayAvailable: Bool {
    nativePhoneDisplaySupported && companionCoordinator.isPaired && companionCoordinator.capabilities?.displayMode == "supported"
  }

  public var phoneDisplayEnabled: Bool {
    phoneDisplayAvailable && hostProfile?.phoneDisplayEnabled == true
  }

  public func setPhoneDisplayEnabled(_ enabled: Bool) throws {
    guard phoneDisplayAvailable, var profile = hostProfile else { return }
    profile.phoneDisplayEnabled = enabled
    try persist(updating: profile, asActive: true)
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

  /// The preferred mode for the next session, and the live mode for the
  /// current one -- mirrors `ConnectionCoordinator.inputMode`. Defaults to
  /// whatever the underlying `RDPClient` was constructed with (Direct Touch
  /// everywhere except a bridge build with no RDPEI capability reporting at
  /// all, which starts in Mouse Compatibility instead).
  public var inputMode: RDPInputMode { connectionCoordinator.inputMode }
  /// What the active (or most recently active) session actually negotiated
  /// for direct-finger input.
  public var touchTransport: RDPTouchTransport { connectionCoordinator.touchTransport }

  /// Changes the preferred mode and persists it as the default for future
  /// launches. Pushes the change live if a session is already connected.
  public func setInputMode(_ mode: RDPInputMode) async {
    await connectionCoordinator.setInputMode(mode)
    UserDefaults.standard.set(mode.rawValue, forKey: Self.inputModeDefaultsKey)
  }

  private static let inputModeDefaultsKey = "modebi.inputMode"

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
    let snapshot = (try? hostProfileStore.load()) ?? HostProfileStore.Snapshot()
    self.savedProfiles = snapshot.profiles
    self.hostProfile = snapshot.activeProfileID.flatMap { id in snapshot.profiles.first { $0.id == id } }
      ?? snapshot.profiles.first
    if let hostProfile {
      companionCoordinator.restoreSavedPairing(for: hostProfile)
    }
    if let savedRawMode = UserDefaults.standard.string(forKey: Self.inputModeDefaultsKey),
       let savedMode = RDPInputMode(rawValue: savedRawMode) {
      let coordinator = connectionCoordinator
      Task { await coordinator.setInputMode(savedMode) }
    }
  }

  /// Adds a new saved profile or updates an existing one (matched by id),
  /// makes it the active profile, and saves its password. Each saved
  /// profile's Keychain password/companion token is independent of the
  /// others -- adding or editing one never touches another's. Throws
  /// `HostProfileStoreError` for an invalid host/port and whatever
  /// `KeychainCredentialStore` throws for a Keychain failure; callers
  /// should surface both as an inline error, not crash.
  public func saveProfile(_ profile: HostProfile, password: String) throws {
    try persist(updating: profile, asActive: true)
    try credentialStore.savePassword(password, for: profile.id)
    hostProfile = profile
    companionCoordinator.restoreSavedPairing(for: profile)
  }

  /// Edits an existing saved profile's details (host/port/username/etc.)
  /// without disturbing its stored password unless `newPassword` is given
  /// -- the Machines dashboard's edit affordance leaves the password field
  /// blank by default, and a blank field must never silently wipe a saved
  /// credential. Updates `hostProfile` too if the edited profile is active.
  public func updateProfile(_ profile: HostProfile, newPassword: String?) throws {
    try persist(updating: profile, asActive: false)
    if let newPassword, !newPassword.isEmpty {
      try credentialStore.savePassword(newPassword, for: profile.id)
    }
    if hostProfile?.id == profile.id {
      hostProfile = profile
    }
  }

  /// Switches the active profile, ending any current RDP session first
  /// since phone-display state and companion pairing are tied to whichever
  /// profile is active. Does not connect; callers that want "pick and
  /// connect" should also call `connectToSavedHostIfNeeded()` after.
  public func selectProfile(_ profile: HostProfile) async {
    guard profile.id != hostProfile?.id else { return }
    await endSession()
    hostProfile = profile
    try? persist(activeProfileID: profile.id)
    companionCoordinator.restoreSavedPairing(for: profile)
    if companionCoordinator.isPaired {
      await companionCoordinator.refreshApps(for: profile)
    }
  }

  /// Removes a saved profile and its credentials. If it was the active
  /// profile, another saved profile (if any) becomes active; otherwise
  /// there's no active profile, matching the first-run state.
  public func deleteProfile(_ profile: HostProfile) async {
    let wasActive = hostProfile?.id == profile.id
    savedProfiles.removeAll { $0.id == profile.id }
    try? credentialStore.deletePassword(for: profile.id)
    if wasActive {
      companionCoordinator.unpair(for: profile)
    } else {
      companionCoordinator.forgetToken(for: profile)
    }
    let newActive = wasActive ? savedProfiles.first : hostProfile
    try? persist(activeProfileID: newActive?.id)
    guard wasActive else { return }
    hostProfile = newActive
    if let newActive {
      companionCoordinator.restoreSavedPairing(for: newActive)
      if companionCoordinator.isPaired {
        await companionCoordinator.refreshApps(for: newActive)
      }
    }
  }

  /// Upserts `profile` into `savedProfiles` by id and persists the
  /// snapshot. `asActive` only affects what's persisted as the active id,
  /// not `hostProfile` itself -- callers set that separately so it updates
  /// in the same observable transaction as other state.
  private func persist(updating profile: HostProfile, asActive: Bool) throws {
    var profiles = savedProfiles
    if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
      profiles[index] = profile
    } else {
      profiles.append(profile)
    }
    let activeID = asActive ? profile.id : hostProfile?.id
    try hostProfileStore.save(.init(profiles: profiles, activeProfileID: activeID))
    savedProfiles = profiles
  }

  private func persist(activeProfileID: UUID?) throws {
    try hostProfileStore.save(.init(profiles: savedProfiles, activeProfileID: activeProfileID))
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
      savedHost: hostProfile,
      viewerPixelSize: ModebiViewportMetrics.currentViewerPixelSize()
    )
    await connect(profile, password: password)
  }

  /// Re-probes every saved profile's reachability. Cheap enough to call on
  /// tab appearance and on every foreground; never blocks the UI since
  /// results land asynchronously and `reachability` just starts empty
  /// (rendered as `.unknown`) until the first probe resolves.
  public func refreshReachability() async {
    let probe = reachabilityProbe
    let profiles = savedProfiles
    reachability = await probe.probeAll(profiles)
  }
}
