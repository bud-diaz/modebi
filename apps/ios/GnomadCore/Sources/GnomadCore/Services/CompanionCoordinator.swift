import Foundation
import Observation

/// Orchestrates pairing/app-discovery/launch against `gnomadd`, parallel to
/// how `ConnectionCoordinator` orchestrates `RDPClient`. Host profile is
/// passed per call (not stored) for the same reason `ConnectionCoordinator`
/// takes its profile in `connect(_:password:)` rather than at construction:
/// the coordinator is a singleton for the app's lifetime, but the MVP's one
/// host profile can be replaced during onboarding.
@Observable
@MainActor
public final class CompanionCoordinator {
  public private(set) var isPaired = false
  public private(set) var hostApps: [HostApp] = []
  public private(set) var capabilities: CapabilitiesResponse?
  public private(set) var lastError: GnomadBridgeError?

  @ObservationIgnored private let client: GnomadBridgeClient
  @ObservationIgnored private let tokenStore: CompanionTokenStore
  @ObservationIgnored private let credentialStore: KeychainCredentialStore
  @ObservationIgnored private let profileStore: HostProfileStore
  @ObservationIgnored private let pinStore: CompanionCertificatePinStore
  @ObservationIgnored private var activePhoneHost: UUID?

  public typealias PollDelay = @Sendable (Int) async -> Void

  /// Prepare the virtual monitor before starting RDP. Never blocks basic RDP on a
  /// missing/old companion; only a confirmed ready phone mode is used as phone mode.
  @discardableResult
  public func prepareDisplay(
    for profile: HostProfile, phone: Bool, attempts: Int = 10,
    delay: PollDelay = { _ in try? await Task.sleep(for: .milliseconds(400)) }
  ) async -> Bool {
    await prepareDisplay(for: profile, mode: phone ? .phone : .mirror, attempts: attempts, delay: delay)
  }

  /// Requests `mode` and waits until the host reports it. `.rotate` needs
  /// the host's `displayRotate` capability; `.phone`/`.mirror` need GNOME
  /// Remote Desktop's `displayMode`. Returns true only for a confirmed
  /// `.phone` or `.rotate`.
  @discardableResult
  public func prepareDisplay(
    for profile: HostProfile, mode requested: DisplayMode, attempts: Int = 10,
    delay: PollDelay = { _ in try? await Task.sleep(for: .milliseconds(400)) }
  ) async -> Bool {
    let supported = requested == .rotate
      ? capabilities?.displayRotate == "supported"
      : capabilities?.displayMode == "supported"
    guard supported,
          let baseURL = profile.companionBaseURL,
          let token = try? tokenStore.readToken(for: profile.id) else { return false }
    let changesHost = requested != .mirror
    do {
      _ = try await client.setDisplayMode(baseURL: baseURL, token: token, mode: requested)
      for index in 0..<max(1, attempts) {
        if index > 0 { await delay(index) }
        let result = try await client.displayMode(baseURL: baseURL, token: token)
        // `status` here is the same support/capability flag as capabilities'
        // displayMode ("supported"/"unsupported") -- the host never reports
        // a transient "ready"/"applying" status, so readiness is purely
        // "has `mode` caught up to what we asked for."
        if result.status == "unsupported" { break }
        if result.mode == requested {
          activePhoneHost = changesHost ? profile.id : nil
          return changesHost
        }
      }
    } catch {
      // An old or temporarily unavailable companion must not block RDP.
      if GnomadBridgeError.wrapping(error) == .unauthorized { clearPairing(for: profile) }
    }
    // A POST may have switched GRD even though readiness failed. Best-effort
    // restore before falling back to the regular mirrored connection.
    if changesHost { _ = try? await client.setDisplayMode(baseURL: baseURL, token: token, mode: .mirror) }
    activePhoneHost = nil
    return false
  }

  /// Only explicit End restores; background suspension intentionally leaves the mode intact.
  /// A Windows primary-mirror session has nothing to restore here: the host's
  /// own 30-second expiry and RDP-disconnect handling are authoritative, and
  /// this never changed any Windows display setting to begin with.
  public func endDisplay(for profile: HostProfile) async {
    guard activePhoneHost == profile.id else { return }
    activePhoneHost = nil
    guard profile.hostPlatform != .windows else { return }
    guard let baseURL = profile.companionBaseURL,
          let token = try? tokenStore.readToken(for: profile.id) else { return }
    _ = try? await client.setDisplayMode(baseURL: baseURL, token: token, mode: .mirror)
  }

  /// What `prepareNotDesk(for:requestedSize:)` actually achieved for the host
  /// about to be connected. `windowsPrimaryMirror`'s sizes are the host's own
  /// response -- the only values that may become the outgoing FreeRDP
  /// target size; `linuxPhoneDisplay` carries no size because GNOME Remote
  /// Desktop confirms only the mode, never a negotiated framebuffer size.
  public enum NotDeskPreparation: Equatable, Sendable {
    case native
    /// Not-Desk was requested but the host did not safely accept it. The
    /// session continues as the ordinary primary-size desktop.
    case nativeFallback(message: String)
    case linuxPhoneDisplay
    /// The Linux host rotated its single primary monitor to portrait; GNOME
    /// Remote Desktop keeps mirroring it at the monitor's own size.
    case linuxRotatedPrimary
    case windowsPrimaryMirror(sourceWidth: Int, sourceHeight: Int, streamWidth: Int, streamHeight: Int)
  }

  public static let nativeFallbackMessage = "Not-Desk mirror unavailable; connecting at primary size."
  public static let rotateFallbackMessage = "Couldn't rotate the monitor; connecting at primary size."

  /// Platform-aware replacement for `prepareDisplay(for:phone:)` when the
  /// caller wants Not-Desk specifically: a Linux host keeps using GNOME
  /// Remote Desktop's `/v1/display/mode`; a Windows host with a supported
  /// desktop server instead posts one short-lived `/v1/desktop/session`
  /// primary-mirror request. Any failure, an unpaired/old/unsupported
  /// companion, or a host that doesn't advertise `desktopServer == "supported"`
  /// all fall back to `.native` -- Not-Desk is always an enhancement to a
  /// connection, never a precondition for one.
  @discardableResult
  public func prepareNotDesk(
    for profile: HostProfile, requestedSize: (width: Int, height: Int),
    method: NotDeskMethod = .defaultMethod
  ) async -> NotDeskPreparation {
    // A freshly paired/refreshed host declares its own platform. The saved
    // profile is only a bootstrap hint for old hosts before capability data is
    // available, never authority that can override the connected host.
    switch capabilities?.platform ?? profile.hostPlatform ?? .linux {
    case .windows:
      return await prepareWindowsPrimaryMirror(for: profile, requestedSize: requestedSize)
    case .linux:
      if method == .rotatePrimary {
        // Never silently swap to extend: the user chose to rotate.
        let rotated = await prepareDisplay(for: profile, mode: .rotate)
        if rotated { return .linuxRotatedPrimary }
        _ = await prepareDisplay(for: profile, mode: .mirror)
        return .nativeFallback(message: Self.rotateFallbackMessage)
      }
      let ready = await prepareDisplay(for: profile, phone: true)
      return ready ? .linuxPhoneDisplay : .nativeFallback(message: Self.nativeFallbackMessage)
    }
  }

  private static func validMirrorDimensions(sourceWidth: Int, sourceHeight: Int, streamWidth: Int, streamHeight: Int) -> Bool {
    sourceWidth > 0 && sourceHeight > 0
      && (200...4096).contains(streamWidth)
      && (200...4096).contains(streamHeight)
      && streamWidth.isMultiple(of: 2)
      && streamHeight.isMultiple(of: 2)
  }

  private func prepareWindowsPrimaryMirror(
    for profile: HostProfile, requestedSize: (width: Int, height: Int)
  ) async -> NotDeskPreparation {
    guard capabilities?.desktopServer == "supported",
          let baseURL = profile.companionBaseURL,
          let token = try? tokenStore.readToken(for: profile.id)
    else { return .nativeFallback(message: Self.nativeFallbackMessage) }
    do {
      let response = try await client.prepareDesktopSession(
        baseURL: baseURL, token: token, width: requestedSize.width, height: requestedSize.height
      )
      guard response.status == "ready", response.mode == .primaryMirror,
            Self.validMirrorDimensions(
              sourceWidth: response.sourceWidth, sourceHeight: response.sourceHeight,
              streamWidth: response.streamWidth, streamHeight: response.streamHeight
            ) else {
        return .nativeFallback(message: Self.nativeFallbackMessage)
      }
      activePhoneHost = profile.id
      return .windowsPrimaryMirror(
        sourceWidth: response.sourceWidth, sourceHeight: response.sourceHeight,
        streamWidth: response.streamWidth, streamHeight: response.streamHeight
      )
    } catch {
      // A busy, malformed, unauthorized, or unreachable companion never
      // blocks ordinary RDP. Unauthorized additionally clears the stale pair.
      if GnomadBridgeError.wrapping(error) == .unauthorized { clearPairing(for: profile) }
      return .nativeFallback(message: Self.nativeFallbackMessage)
    }
  }

  public init(
    client: GnomadBridgeClient,
    tokenStore: CompanionTokenStore,
    credentialStore: KeychainCredentialStore = KeychainCredentialStore(access: SecurityKeychainAccess()),
    profileStore: HostProfileStore = HostProfileStore(),
    pinStore: CompanionCertificatePinStore = CompanionCertificatePinStore(access: SecurityKeychainAccess())
  ) {
    self.client = client
    self.tokenStore = tokenStore
    self.credentialStore = credentialStore
    self.profileStore = profileStore
    self.pinStore = pinStore
  }

  /// Call once at startup (after `HostProfileStore.load()`) so a token
  /// saved in a previous launch is reflected without re-pairing.
  public func restoreSavedPairing(for profile: HostProfile) {
    isPaired = (try? tokenStore.readToken(for: profile.id)) != nil
  }

  public func pair(code: String, host profile: HostProfile) async {
    lastError = nil
    guard let baseURL = profile.companionBaseURL else {
      lastError = .network("This host profile doesn't have a valid companion address.")
      return
    }
    do {
      let response = try await client.pair(baseURL: baseURL, code: code)
      try tokenStore.saveToken(response.token, for: profile.id)
      if let desktop = response.desktopServer {
        var pairedProfile = profile
        pairedProfile.hostPlatform = .windows
        pairedProfile.rdpPort = desktop.port
        pairedProfile.username = desktop.username
        pairedProfile.security = .nla
        try credentialStore.savePassword(desktop.password, for: profile.id)
        try pinStore.saveFingerprint(desktop.certFingerprint, for: profile.id)
        let snapshot = try profileStore.load()
        var profiles = snapshot.profiles
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) { profiles[index] = pairedProfile }
        else { profiles.append(pairedProfile) }
        try profileStore.save(.init(profiles: profiles, activeProfileID: snapshot.activeProfileID ?? profile.id))
      }
      isPaired = true
      await refreshApps(for: profile)
    } catch {
      isPaired = false
      lastError = GnomadBridgeError.wrapping(error)
    }
  }

  public func refreshApps(for profile: HostProfile) async {
    guard let baseURL = profile.companionBaseURL,
          let token = try? tokenStore.readToken(for: profile.id)
    else { return }
    do {
      capabilities = try await client.capabilities(baseURL: baseURL, token: token)
      hostApps = try await client.listApps(baseURL: baseURL, token: token)
    } catch {
      handleFailure(error, for: profile)
    }
  }

  /// Best-effort live poll for fields that can change mid-session (today:
  /// `secureDesktopActive`) -- unlike `refreshApps`, never surfaces a
  /// visible error or clears pairing on a transient failure, and never
  /// overwrites existing capabilities with `nil` on one: the RDP session's
  /// own connection state is already the authoritative signal for anything
  /// actually wrong with the connection.
  public func refreshCapabilitiesSilently(for profile: HostProfile) async {
    guard let baseURL = profile.companionBaseURL,
          let token = try? tokenStore.readToken(for: profile.id)
    else { return }
    if let fresh = try? await client.capabilities(baseURL: baseURL, token: token) {
      capabilities = fresh
    }
  }

  @discardableResult
  public func launchApp(_ app: HostApp, host profile: HostProfile) async -> Bool {
    guard let baseURL = profile.companionBaseURL,
          let token = try? tokenStore.readToken(for: profile.id)
    else {
      lastError = .network("Not paired with a companion host.")
      return false
    }
    do {
      _ = try await client.launchApp(baseURL: baseURL, token: token, id: app.id)
      return true
    } catch {
      handleFailure(error, for: profile)
      return false
    }
  }

  /// Explicit "forget this companion pairing," surfaced in Settings --
  /// also the self-healing path `handleFailure` reaches for automatically:
  /// `gnomadd` keeps only one active token (see docs/security.md), so a
  /// pairing from elsewhere silently invalidates this device's token, and
  /// the previous behavior left the app stuck "paired" but permanently
  /// failing with no way back into PairHostView (its icon disables itself
  /// once isPaired is true).
  public func unpair(for profile: HostProfile) {
    clearPairing(for: profile)
  }

  /// Deletes a saved profile's companion token without touching
  /// `isPaired`/`hostApps`/`capabilities`, which reflect whichever profile
  /// is currently active. Use `unpair(for:)` instead when forgetting the
  /// active profile.
  public func forgetToken(for profile: HostProfile) {
    try? tokenStore.deleteToken(for: profile.id)
  }

  private func handleFailure(_ error: Error, for profile: HostProfile) {
    let wrapped = GnomadBridgeError.wrapping(error)
    lastError = wrapped
    if wrapped == .unauthorized {
      clearPairing(for: profile)
    }
  }

  private func clearPairing(for profile: HostProfile) {
    try? tokenStore.deleteToken(for: profile.id)
    isPaired = false
    hostApps = []
    capabilities = nil
  }
}
