import GnomadCore
import SwiftUI
import UIKit

/// The root dashboard destinations. Kept as a typealias so the app-state
/// API reads the same as before the three-tab IA (spec 6.1).
public typealias GnomadTab = GnomadRootTab

/// Native RDP bridge capabilities are build-target facts, not host features.
/// The official app can negotiate an RDP draft at a Windows host's accepted
/// stream size, but its external FreeRDP does not support Linux's separate
/// DISP-based phone-display path.
public struct NativeNotDeskBridgeCapabilities: Sendable, Equatable {
  public var linuxPhoneDisplay: Bool
  public var windowsPrimaryMirror: Bool

  public init(linuxPhoneDisplay: Bool = true, windowsPrimaryMirror: Bool = true) {
    self.linuxPhoneDisplay = linuxPhoneDisplay
    self.windowsPrimaryMirror = windowsPrimaryMirror
  }
}

@Observable
@MainActor
public final class GnomadAppState {
  public var selectedTab: GnomadTab = .machines
  public var rdpState: RDPConnectionState = .disconnected
  public var hostProfile: HostProfile?
  public private(set) var savedProfiles: [HostProfile] = []
  /// Reachability of every *saved* profile, keyed by id -- a bare TCP probe,
  /// never a real RDP handshake (see `HostReachabilityProbe`). The active
  /// profile's row should prefer `connectionCoordinator.state` instead;
  /// this dict only covers hosts nobody is currently connected to.
  public private(set) var reachability: [UUID: MachineAvailability] = [:]
  /// True while a reachability sweep is in flight, so cards can say
  /// "Checking…" instead of a premature "Status unknown".
  public private(set) var isCheckingReachability = false
  /// The pre-session connection experience, or `nil` on the dashboard.
  /// Only `beginConnection`/`connectionStateDidChange` mutate it, and only
  /// from real events -- see `ConnectionFlow`.
  public private(set) var connectionFlow: ConnectionFlow?
  /// Newest-first local session history for the Activity tab.
  public private(set) var sessionHistory: [SessionHistoryEntry] = []
  /// User-defined "launch GNOMAD Terminal, then run this command" shortcuts
  /// -- global across every saved machine, not host-specific.
  public private(set) var customShortcuts: [CustomTerminalShortcut] = []
  public let connectionCoordinator: ConnectionCoordinator
  public let companionCoordinator: CompanionCoordinator
  public let filesCoordinator: FilesCoordinator
  public let terminalCoordinator: TerminalCoordinator

  @ObservationIgnored private let hostProfileStore: HostProfileStore
  @ObservationIgnored private let credentialStore: KeychainCredentialStore
  @ObservationIgnored private let rdpClient: RDPClient
  @ObservationIgnored private let notDeskBridgeCapabilities: NativeNotDeskBridgeCapabilities
  @ObservationIgnored private let reachabilityProbe = HostReachabilityProbe()
  @ObservationIgnored private let sessionHistoryStore: SessionHistoryStore
  @ObservationIgnored private let customTerminalShortcutStore: CustomTerminalShortcutStore
  @ObservationIgnored private var connectionGeneration = 0
  /// History entry for the attempt in flight, or the live session it became.
  @ObservationIgnored private var currentHistoryEntry: SessionHistoryEntry?
  /// Polls `/v1/capabilities` for `secureDesktopActive` while a Windows
  /// Desktop session is live -- see `connectionStateDidChange`. `nil`
  /// whenever nothing needs polling.
  @ObservationIgnored private var secureDesktopPollTask: Task<Void, Never>?

  public var phoneDisplayAvailable: Bool {
    guard companionCoordinator.isPaired else { return false }
    switch companionCoordinator.capabilities?.platform ?? hostProfile?.hostPlatform ?? .linux {
    case .linux:
      return notDeskBridgeCapabilities.linuxPhoneDisplay
        && companionCoordinator.capabilities?.displayMode == "supported"
    case .windows:
      return notDeskBridgeCapabilities.windowsPrimaryMirror
        && companionCoordinator.capabilities?.desktopServer == "supported"
    }
  }

  public var phoneDisplayEnabled: Bool {
    phoneDisplayAvailable && hostProfile?.phoneDisplayEnabled == true
  }

  /// True when the paired Windows host itself reports mirror support, but
  /// this build has `windowsPrimaryMirror` gated off client-side (rendering
  /// quality isn't there yet) -- distinct from a host that genuinely doesn't
  /// support it, so Setup can say "Coming Soon" rather than "unsupported".
  public var phoneDisplayComingSoon: Bool {
    guard companionCoordinator.isPaired,
      (companionCoordinator.capabilities?.platform ?? hostProfile?.hostPlatform) == .windows
    else { return false }
    return !notDeskBridgeCapabilities.windowsPrimaryMirror
      && companionCoordinator.capabilities?.desktopServer == "supported"
  }

  /// Truthful live status, not a static capability gate: whether the
  /// Windows host's secure desktop (UAC consent prompt, Win+L lock screen)
  /// is currently blocking capture on the active session. Kept fresh by
  /// `secureDesktopPollTask` while `.connected`; `false` the instant the
  /// session isn't live, never a stale leftover value.
  public var secureDesktopActive: Bool {
    guard rdpState == .connected else { return false }
    return companionCoordinator.capabilities?.secureDesktopActive ?? false
  }

  /// Disclosure-only snapshot of what the most recent Not-Desk preparation
  /// actually achieved -- `.native` once no session is in flight or the host
  /// turned out unsupported. Never a saved monitor configuration; it exists
  /// purely for Setup/the active-session view to show the real negotiated
  /// size truthfully (see `docs/*windows-not-desk*` copy requirements).
  public private(set) var notDeskPreparation: CompanionCoordinator.NotDeskPreparation = .native

  public func setPhoneDisplayEnabled(_ enabled: Bool) throws {
    guard phoneDisplayAvailable, var profile = hostProfile else { return }
    profile.phoneDisplayEnabled = enabled
    try persist(updating: profile, asActive: true)
    hostProfile = profile
  }

  /// The active host's chosen Not-Desk portrait shape, or the documented
  /// default for a host with no saved choice yet.
  public var notDeskPortraitPreset: NotDeskPortraitPreset {
    hostProfile?.notDeskPortraitPreset ?? .defaultPreset
  }

  /// Persists `preset` for the active host only. Takes effect on the next
  /// Not-Desk session, not one already connected -- see
  /// `docs/not-desk-portrait-presets.md`.
  public func setNotDeskPortraitPreset(_ preset: NotDeskPortraitPreset) throws {
    guard phoneDisplayAvailable, var profile = hostProfile else { return }
    profile.notDeskPortraitPreset = preset
    try persist(updating: profile, asActive: true)
    hostProfile = profile
  }

  /// The active host's chosen Not-Desk UI scale ("DPI hint"), or the
  /// documented default for a host with no saved choice yet.
  public var notDeskScale: NotDeskScale {
    hostProfile?.notDeskScale ?? .defaultScale
  }

  /// Persists `scale` for the active host only. Takes effect on the next
  /// Not-Desk session, not one already connected. Resets any saved
  /// fine-tune value -- it may no longer fall within the new preset's
  /// `fineTuneRange`, so the slider always starts back at the new preset's
  /// minimum rather than carrying over a stale value.
  public func setNotDeskScale(_ scale: NotDeskScale) throws {
    guard phoneDisplayAvailable, var profile = hostProfile else { return }
    profile.notDeskScale = scale
    profile.notDeskScaleFineTunePercent = nil
    try persist(updating: profile, asActive: true)
    hostProfile = profile
  }

  /// The actual percent to request: the saved fine-tune value if present and
  /// still valid for the current preset's range, else the preset's own base
  /// value. Falls back defensively -- e.g. if the preset changed after a
  /// fine-tune was saved -- rather than requesting something out of range.
  public var notDeskEffectiveScalePercent: UInt32 {
    let scale = notDeskScale
    if let fineTune = hostProfile?.notDeskScaleFineTunePercent, scale.fineTuneRange.contains(fineTune) {
      return fineTune
    }
    return scale.percent
  }

  /// Persists a fine-tuned percent for the active host, clamped into the
  /// current preset's range. Takes effect on the next Not-Desk session.
  public func setNotDeskScaleFineTune(_ percent: UInt32) throws {
    guard phoneDisplayAvailable, var profile = hostProfile else { return }
    let range = notDeskScale.fineTuneRange
    profile.notDeskScaleFineTunePercent = min(max(percent, range.lowerBound), range.upperBound)
    try persist(updating: profile, asActive: true)
    hostProfile = profile
  }

  /// Whether the paired host can rotate its primary monitor for Not-Desk
  /// (Linux only; the host decides from its own `gdctl`/display setup).
  public var notDeskRotateAvailable: Bool {
    guard phoneDisplayAvailable else { return false }
    let platform = companionCoordinator.capabilities?.platform ?? hostProfile?.hostPlatform ?? .linux
    return platform == .linux && companionCoordinator.capabilities?.displayRotate == "supported"
  }

  /// The active host's Not-Desk method. A saved `.rotatePrimary` reads as
  /// `.extend` whenever the host can't rotate right now.
  public var notDeskMethod: NotDeskMethod {
    let saved = hostProfile?.notDeskMethod ?? .defaultMethod
    return saved == .rotatePrimary && !notDeskRotateAvailable ? .extend : saved
  }

  /// Persists `method` for the active host. Takes effect on the next
  /// Not-Desk session.
  public func setNotDeskMethod(_ method: NotDeskMethod) throws {
    guard phoneDisplayAvailable, var profile = hostProfile else { return }
    guard method != .rotatePrimary || notDeskRotateAvailable else { return }
    profile.notDeskMethod = method
    try persist(updating: profile, asActive: true)
    hostProfile = profile
  }

  /// The actual Not-Desk request size for the active host right now --
  /// resolves `.fillScreen` against the live on-device viewport, same as a
  /// real connect would. Setup's preview label reads this, not
  /// `preset.width`/`height` directly, or it'd show `.fillScreen`'s stale
  /// static fallback instead of the real number.
  public var notDeskRequestedPixelSize: (width: Int, height: Int) {
    NotDeskPortraitPreset.notDeskRequestSize(
      for: hostProfile,
      connectingHost: hostProfile?.host ?? "",
      liveViewerPixelSize: GnomadViewportMetrics.currentViewerPixelSize()
    )
  }

  /// Low-level connect used by the RDP autolaunch spike: prepares the host
  /// display (phone mode when enabled) and launches RDP. User-facing
  /// connects go through `beginConnection(to:)`, which runs these same two
  /// steps but reports each one as a real `ConnectionFlow` stage.
  public func connect(_ profile: RDPConnectionProfile, password: String) async {
    let phone = await prepareDisplay(for: profile)
    await launchSession(profile, password: password, phone: phone)
  }

  /// Finishes the host display restart before RDP launches. A missing
  /// companion leaves the existing mirrored connection unchanged. Returns
  /// `.native` whenever Not-Desk isn't in play, so `launchSession` never has
  /// to re-derive whether the host actually prepared something.
  private func prepareDisplay(for profile: RDPConnectionProfile) async -> CompanionCoordinator.NotDeskPreparation {
    // `profile.host` may be the saved host's Tailscale fallback address
    // (see `resolvedHost` in `RDPConnectionProfile.init(savedHost:...)`),
    // not `hostProfile.host` itself -- match against either so the
    // staleness guard doesn't misfire for a legitimate Tailscale connect.
    guard let hostProfile else {
      notDeskPreparation = .native
      return .native
    }
    let matchingHost = profile.host.caseInsensitiveCompare(hostProfile.host) == .orderedSame
      || (hostProfile.tailscaleHost.map { profile.host.caseInsensitiveCompare($0) == .orderedSame } ?? false)
    guard matchingHost else {
      notDeskPreparation = .native
      return .native
    }
    guard phoneDisplayEnabled else {
      // A Windows host's `prepareDisplay(for:phone:)` call below is always a
      // same-method no-op (it only ever acts on `displayMode`, Linux-only),
      // matching the ordinary mirrored-Desktop fallback for every platform.
      _ = await companionCoordinator.prepareDisplay(for: hostProfile, phone: false)
      notDeskPreparation = .native
      return .native
    }
    // Guards against a stale/different host's saved preset leaking in if
    // `hostProfile` and `profile` ever disagree (see
    // `NotDeskPortraitPreset.notDeskRequestSize`'s own host match).
    let size = NotDeskPortraitPreset.notDeskRequestSize(
      for: hostProfile, connectingHost: profile.host,
      liveViewerPixelSize: GnomadViewportMetrics.currentViewerPixelSize()
    )
    let result = await companionCoordinator.prepareNotDesk(
      for: hostProfile, requestedSize: size, method: notDeskMethod
    )
    notDeskPreparation = result
    return result
  }

  private func launchSession(
    _ profile: RDPConnectionProfile, password: String, phone: CompanionCoordinator.NotDeskPreparation
  ) async {
    var target = profile
    switch phone {
    case .native, .nativeFallback:
      break
    case .linuxRotatedPrimary:
      // GNOME Remote Desktop streams the rotated monitor at its own size;
      // the existing resize handling adopts whatever the host sends.
      break
    case .linuxPhoneDisplay:
      let size = NotDeskPortraitPreset.notDeskRequestSize(
        for: hostProfile, connectingHost: profile.host,
        liveViewerPixelSize: GnomadViewportMetrics.currentViewerPixelSize()
      )
      target.preferredWidth = size.width
      target.preferredHeight = size.height
    case .windowsPrimaryMirror(_, _, let streamWidth, let streamHeight):
      // Only the host's own accepted stream size, never the local request --
      // the host is authoritative over what it actually negotiated.
      target.preferredWidth = streamWidth
      target.preferredHeight = streamHeight
    }
    // Windows primary mirror needs only its host-accepted draft dimensions;
    // Linux's distinct DISP path is the only mode that needs the patched
    // next-session phone-display switch.
    let isLinuxPhoneDisplay: Bool
    if case .linuxPhoneDisplay = phone { isLinuxPhoneDisplay = true } else { isLinuxPhoneDisplay = false }
    (rdpClient as? FreeRDPAdapter)?.setPhoneDisplayModeForNextSession(isLinuxPhoneDisplay)
    (rdpClient as? FreeRDPAdapter)?.setNotDeskScaleForNextSession(notDeskEffectiveScalePercent)
    await connectionCoordinator.connect(target, password: password)
  }

  // MARK: Connection flow (docs/gnomad-redesign-spec.md section 8)

  /// The single user-connect entry point (machine card, Connect button,
  /// host-app launch). Starts at most one attempt: taps while a flow is
  /// active or a session is live are ignored (spec 7.3: no duplicate
  /// connection requests from double taps).
  public func beginConnection(to profile: HostProfile) {
    if let connectionFlow, !connectionFlow.isFailed { return }
    let state = connectionCoordinator.state
    guard state != .connecting, state != .connected else { return }

    connectionGeneration += 1
    let generation = connectionGeneration
    connectionFlow = ConnectionFlow(
      profileID: profile.id,
      hostName: ConnectionFlow.sanitizedHostName(profile.displayName),
      stage: .locating,
      endpointConfirmed: false,
      adaptsDisplay: false,
      generation: generation
    )
    currentHistoryEntry = SessionHistoryEntry(
      profileID: profile.id,
      machineLabel: ConnectionFlow.sanitizedHostName(profile.displayName, limit: 40),
      startedAt: Date(),
      outcome: .failed
    )
    UISelectionFeedbackGenerator().selectionChanged()
    Task { await runConnection(to: profile, generation: generation) }
  }

  private func runConnection(to profile: HostProfile, generation: Int) async {
    // Switching profiles ends any other live session first and restores
    // this profile's own companion pairing.
    await selectProfile(profile)
    guard isCurrent(generation) else { return }

    // LOCATING: a real TCP probe of the saved (primary) endpoint, falling
    // back to the Tailscale address -- if one is saved -- only when the
    // primary probe positively failed.
    var availability = await reachabilityProbe.probe(host: profile.host, port: profile.rdpPort)
    guard isCurrent(generation) else { return }
    var usedTailscale = false
    if availability == .offline, let tailscaleHost = profile.tailscaleHost, !tailscaleHost.isEmpty {
      let fallbackAvailability = await reachabilityProbe.probe(host: tailscaleHost, port: profile.rdpPort)
      guard isCurrent(generation) else { return }
      if fallbackAvailability != .offline {
        availability = fallbackAvailability
        usedTailscale = true
      }
    }
    reachability[profile.id] = availability
    if availability == .offline {
      let message = profile.tailscaleHost?.isEmpty == false
        ? ConnectionStageCopy.unreachableBoth(hostName: ConnectionFlow.sanitizedHostName(profile.displayName), port: profile.rdpPort)
        : ConnectionStageCopy.unreachable(hostName: ConnectionFlow.sanitizedHostName(profile.displayName), port: profile.rdpPort)
      failConnection(message, canRetry: true)
      return
    }
    // FOUND only when the probe positively confirmed the endpoint; an
    // inconclusive probe proceeds on the saved endpoint without claiming it.
    connectionFlow?.endpointConfirmed = availability == .available
    connectionFlow?.connectedVia = usedTailscale ? .tailscale : .primary

    guard let password = try? credentialStore.readPassword(for: profile.id) else {
      failConnection("There's no saved password for this machine. Edit it in Machines to add one.", canRetry: false)
      return
    }
    let rdpProfile = RDPConnectionProfile(
      savedHost: profile,
      viewerPixelSize: GnomadViewportMetrics.currentViewerPixelSize(),
      resolvedHost: usedTailscale ? profile.tailscaleHost : nil,
      // selectProfile() above already refreshed isPaired for this exact
      // profile.id, so this reflects a token proven to belong to this host,
      // not a stale pairing from whatever profile was active before.
      isTrustedViaPairing: companionCoordinator.isPaired
    )

    // ADAPTING: only when the companion is really reshaping the host display.
    if phoneDisplayEnabled {
      connectionFlow?.adaptsDisplay = true
      connectionFlow?.stage = .adapting
    }
    let phone = await prepareDisplay(for: rdpProfile)
    guard isCurrent(generation) else {
      // Cancelled mid-adapt: put the host display back the way it was.
      if case .linuxPhoneDisplay = phone { await companionCoordinator.endDisplay(for: profile) }
      if case .windowsPrimaryMirror = phone { await companionCoordinator.endDisplay(for: profile) }
      if case .linuxRotatedPrimary = phone { await companionCoordinator.endDisplay(for: profile) }
      return
    }

    // NEGOTIATING: the RDP handshake. The native session view mounts over
    // SwiftUI here and shows this stage itself until the first frame.
    connectionFlow?.stage = .negotiating
    await launchSession(rdpProfile, password: password, phone: phone)
  }

  /// Aborts the attempt in flight. Bumping the generation makes every
  /// pending callback of the old attempt drop itself, so a late probe or
  /// display result can never open a session (spec 8.3).
  public func cancelConnection() {
    guard let flow = connectionFlow else { return }
    connectionGeneration += 1
    connectionFlow = nil
    if !flow.isFailed { finishHistoryEntry(.cancelled) }
    if flow.stage == .negotiating || flow.stage == .reconnecting || connectionCoordinator.userWantsConnection {
      Task { await endSession() }
    }
  }

  /// Retry from the failure state: a fresh attempt with fresh stages.
  public func retryConnection() {
    guard let flow = connectionFlow,
          let profile = savedProfiles.first(where: { $0.id == flow.profileID }) else {
      connectionFlow = nil
      return
    }
    connectionFlow = nil
    beginConnection(to: profile)
  }

  public func dismissConnectionFailure() {
    connectionGeneration += 1
    connectionFlow = nil
    selectedTab = .machines
    if connectionCoordinator.userWantsConnection {
      Task { await endSession() }
    }
  }

  /// Feeds real `RDPConnectionState` transitions into the flow. Called by
  /// `RootView` on every change of `connectionCoordinator.state`.
  public func connectionStateDidChange(to state: RDPConnectionState) {
    // Stopped unconditionally up front, every transition -- `.connected`
    // below is the only case that restarts it. Simpler and safer than
    // remembering to stop it in each of the other four cases individually.
    if state != .connected {
      stopSecureDesktopPoll()
    }
    switch state {
    case .connected:
      // READY: the bridge reported a usable session; the live desktop is up.
      if connectionFlow != nil || currentHistoryEntry?.outcome != .connected {
        startHistorySession()
      }
      connectionFlow = nil
      UINotificationFeedbackGenerator().notificationOccurred(.success)
      startSecureDesktopPollIfNeeded()

    case .failed(let message):
      guard let profile = hostProfile else { return }
      let wasLive = currentHistoryEntry?.outcome == .connected
      if wasLive {
        stampHistoryEnd()
      } else {
        finishHistoryEntry(.failed)
      }
      connectionGeneration += 1
      connectionFlow = ConnectionFlow(
        profileID: profile.id,
        hostName: ConnectionFlow.sanitizedHostName(profile.displayName),
        stage: .failed(reason: message, canRetry: true),
        endpointConfirmed: connectionFlow?.endpointConfirmed ?? false,
        adaptsDisplay: connectionFlow?.adaptsDisplay ?? false,
        generation: connectionGeneration
      )
      UINotificationFeedbackGenerator().notificationOccurred(.warning)

    case .connecting:
      // An automatic reconnect (foreground after background) with no
      // user-started flow: show it, truthfully, as reconnecting.
      guard connectionFlow == nil, let profile = hostProfile else { return }
      connectionGeneration += 1
      connectionFlow = ConnectionFlow(
        profileID: profile.id,
        hostName: ConnectionFlow.sanitizedHostName(profile.displayName),
        stage: .reconnecting,
        endpointConfirmed: true,
        adaptsDisplay: false,
        generation: connectionGeneration
      )
      if currentHistoryEntry == nil || currentHistoryEntry?.endedAt != nil {
        currentHistoryEntry = SessionHistoryEntry(
          profileID: profile.id,
          machineLabel: ConnectionFlow.sanitizedHostName(profile.displayName, limit: 40),
          startedAt: Date(),
          outcome: .failed
        )
      }

    case .reconnecting:
      // Paused for background; the session will retry on foreground.
      stampHistoryEnd()

    case .disconnected:
      // Ephemeral disclosure state only -- the host's own expiry/disconnect
      // handling is authoritative over the actual Windows mirror session.
      notDeskPreparation = .native
      if currentHistoryEntry?.outcome == .connected {
        stampHistoryEnd()
      }
      // Ignore the transient disconnect `selectProfile` causes while an
      // attempt is still locating/adapting; react only once RDP was involved.
      if let flow = connectionFlow, flow.stage == .locating || flow.stage == .adapting || flow.isFailed {
        return
      }
      if connectionFlow != nil {
        // Cancelled from the native negotiation overlay.
        finishHistoryEntry(.cancelled)
        connectionGeneration += 1
        connectionFlow = nil
      }
      selectedTab = .machines
      // A session ended from the native Node: release the reconnect intent
      // and restore the host display so nothing reconnects behind the
      // user's back on next foreground.
      if connectionCoordinator.userWantsConnection {
        Task { await endSession() }
      }
    }
  }

  private func isCurrent(_ generation: Int) -> Bool {
    connectionFlow?.generation == generation && connectionFlow?.isFailed == false
  }

  private func failConnection(_ reason: String, canRetry: Bool) {
    connectionFlow?.stage = .failed(reason: reason, canRetry: canRetry)
    finishHistoryEntry(.failed)
    UINotificationFeedbackGenerator().notificationOccurred(.warning)
  }

  // MARK: Session history

  public func clearSessionHistory() {
    sessionHistoryStore.clear()
    sessionHistory = []
  }

  // MARK: Custom terminal shortcuts

  public func addOrUpdateShortcut(_ shortcut: CustomTerminalShortcut) {
    customShortcuts = customTerminalShortcutStore.save(shortcut)
  }

  public func deleteShortcut(_ shortcut: CustomTerminalShortcut) {
    customShortcuts = customTerminalShortcutStore.delete(shortcut.id)
  }

  private func startHistorySession() {
    guard var entry = currentHistoryEntry else { return }
    entry.outcome = .connected
    entry.endedAt = nil
    currentHistoryEntry = entry
    sessionHistory = sessionHistoryStore.record(entry)
  }

  private func stampHistoryEnd() {
    guard var entry = currentHistoryEntry, entry.outcome == .connected, entry.endedAt == nil else { return }
    entry.endedAt = Date()
    currentHistoryEntry = entry
    sessionHistory = sessionHistoryStore.record(entry)
  }

  /// Records a pre-session outcome (failed/cancelled) once per attempt.
  private func finishHistoryEntry(_ outcome: SessionHistoryEntry.Outcome) {
    guard var entry = currentHistoryEntry, entry.outcome != .connected, entry.endedAt == nil else { return }
    entry.outcome = outcome
    entry.endedAt = Date()
    currentHistoryEntry = entry
    sessionHistory = sessionHistoryStore.record(entry)
  }

  /// Only Windows hosts can ever report `secureDesktopActive` (see
  /// `DesktopServerService::secure_desktop_active` on the host side --
  /// always `false` on Linux), so Linux sessions never pay for a poll
  /// loop that can never have anything to report. Prefers the live,
  /// just-fetched `capabilities?.platform` over the persisted
  /// `profile.hostPlatform` -- same fallback order as
  /// `phoneDisplayAvailable`/`phoneDisplayComingSoon` and
  /// `CompanionCoordinator`'s own internal platform checks, for the same
  /// reason: `hostPlatform` is only ever set once, inside `pair()`, and a
  /// profile that predates that field (or was paired before Windows
  /// support existed) would otherwise silently never start this poll at
  /// all, with no error or indication anything was wrong.
  private func startSecureDesktopPollIfNeeded() {
    guard secureDesktopPollTask == nil,
      let profile = hostProfile,
      (companionCoordinator.capabilities?.platform ?? profile.hostPlatform) == .windows
    else { return }
    var lastReported = false
    secureDesktopPollTask = Task { [weak self] in
      while !Task.isCancelled {
        guard let self, let profile = self.hostProfile else { return }
        await self.companionCoordinator.refreshCapabilitiesSilently(for: profile)
        let active = self.companionCoordinator.capabilities?.secureDesktopActive ?? false
        if active != lastReported {
          lastReported = active
          await self.rdpClient.setSecureDesktopActive(active)
        }
        try? await Task.sleep(for: .seconds(2))
      }
    }
  }

  private func stopSecureDesktopPoll() {
    secureDesktopPollTask?.cancel()
    secureDesktopPollTask = nil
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

  private static let inputModeDefaultsKey = "gnomad.inputMode"

  public init(
    client: RDPClient,
    notDeskBridgeCapabilities: NativeNotDeskBridgeCapabilities = NativeNotDeskBridgeCapabilities(),
    hostProfileStore: HostProfileStore = HostProfileStore(),
    credentialStore: KeychainCredentialStore = KeychainCredentialStore(access: SecurityKeychainAccess()),
    sessionHistoryStore: SessionHistoryStore = SessionHistoryStore(),
    customTerminalShortcutStore: CustomTerminalShortcutStore = CustomTerminalShortcutStore(),
    companionCoordinator: CompanionCoordinator = CompanionCoordinator(
      client: URLSessionGnomadBridgeClient(),
      tokenStore: CompanionTokenStore(access: SecurityKeychainAccess())
    ),
    filesCoordinator: FilesCoordinator = FilesCoordinator(
      client: URLSessionGnomadBridgeClient(),
      tokenStore: CompanionTokenStore(access: SecurityKeychainAccess())
    ),
    terminalCoordinator: TerminalCoordinator = TerminalCoordinator(
      client: URLSessionGnomadBridgeClient(),
      transport: URLSessionTerminalTransport(),
      tokenStore: CompanionTokenStore(access: SecurityKeychainAccess())
    )
  ) {
    self.connectionCoordinator = ConnectionCoordinator(client: client)
    self.rdpClient = client
    self.notDeskBridgeCapabilities = notDeskBridgeCapabilities
    self.companionCoordinator = companionCoordinator
    self.filesCoordinator = filesCoordinator
    self.terminalCoordinator = terminalCoordinator
    self.hostProfileStore = hostProfileStore
    self.credentialStore = credentialStore
    self.sessionHistoryStore = sessionHistoryStore
    self.sessionHistory = sessionHistoryStore.load()
    self.customTerminalShortcutStore = customTerminalShortcutStore
    self.customShortcuts = customTerminalShortcutStore.load()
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

  /// Reloads persisted host profiles after pairing updates companion-provided
  /// Windows RDP settings. Keeps the in-memory active profile in sync without
  /// resetting connection/UI state.
  public func reloadSavedProfiles() {
    guard let snapshot = try? hostProfileStore.load() else { return }
    savedProfiles = snapshot.profiles
    if let activeID = snapshot.activeProfileID,
       let active = snapshot.profiles.first(where: { $0.id == activeID }) {
      hostProfile = active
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
    sessionHistory = sessionHistoryStore.removeEntries(for: profile.id)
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

  /// After launching a host app, brings up the live desktop it opened on.
  /// Routes through `beginConnection` so the attempt shows real stages;
  /// does nothing if a session is already live or starting.
  public func connectToSavedHostIfNeeded() {
    guard let hostProfile else { return }
    beginConnection(to: hostProfile)
  }

  /// Re-probes every saved profile's reachability. Cheap enough to call on
  /// tab appearance and on every foreground; never blocks the UI since
  /// results land asynchronously and `reachability` just starts empty
  /// (rendered as `.unknown`) until the first probe resolves.
  public func refreshReachability() async {
    let probe = reachabilityProbe
    let profiles = savedProfiles
    isCheckingReachability = true
    reachability = await probe.probeAll(profiles)
    isCheckingReachability = false
  }
}
