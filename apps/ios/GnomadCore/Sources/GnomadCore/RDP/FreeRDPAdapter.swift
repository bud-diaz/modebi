import Foundation

public enum FreeRDPAdapterError: LocalizedError, Equatable {
  case engineUnavailable
  case nonLocalHostRequiresExplicitTrust(String)

  public var errorDescription: String? {
    switch self {
    case .engineUnavailable:
      "FreeRDP engine is not linked yet"
    case .nonLocalHostRequiresExplicitTrust(let host):
      "Refusing to launch RDP outside the local/VPN scope without explicit trust: \(host). To allow it, turn on \"Allow connecting outside LAN/VPN\" in the machine's details."
    }
  }
}

@MainActor
public final class FreeRDPAdapter: RDPClient {
  public enum SessionEvent: Equatable {
    case connected
    case failed(message: String)
    case disconnected
    /// Reported by the native bridge whenever the RDPEI channel's negotiated
    /// state changes (connect, disconnect, or a failed contact send). Routed
    /// through the same per-attempt sink as the other cases, so a stale
    /// session from a superseded `connect()` can never clobber live state.
    case touchTransport(RDPTouchTransport)
  }
  public typealias SessionEventSink = @MainActor (SessionEvent) -> Void
  public typealias SessionLauncher = @MainActor (FreeRDPBookmarkDraft, @escaping SessionEventSink) async throws -> Void

  public typealias ResizeSink = @MainActor (Int, Int) -> Void
  public typealias ShortcutSink = @MainActor (RDPKeyboardShortcut) -> Void
  public typealias InputModeSink = @MainActor (RDPInputMode) -> Void

  private var generation = 0
  private let certificatePolicy: FreeRDPBookmarkDraft.CertificatePolicy
  /// Looks up a fingerprint captured during companion pairing for a given
  /// profile, if any -- when present, it takes priority over the adapter's
  /// fixed `certificatePolicy` for that one connection (see
  /// `CompanionCertificatePinStore`). Returning `nil` falls back to
  /// `certificatePolicy` unchanged, so hosts never paired through the
  /// companion API behave exactly as before.
  private let pinnedFingerprintLookup: (@MainActor (RDPConnectionProfile) -> String?)?
  private let launchSession: SessionLauncher?
  private let dismissSession: (@MainActor () -> Void)?
  private let toggleKeyboardHandler: (@MainActor () -> Void)?
  private let sendShortcut: ShortcutSink?
  private let resizeSession: ResizeSink?
  private let configurePhoneDisplay: (@MainActor (Bool) -> Void)?
  private let configureNotDeskScale: (@MainActor (UInt32) -> Void)?
  private let setInputModeOnSession: InputModeSink?
  private let setSecureDesktopActiveOnSession: (@MainActor (Bool) -> Void)?

  /// Configures the next native session before `connect` invokes the bridge launcher.
  public func setPhoneDisplayModeForNextSession(_ enabled: Bool) {
    configurePhoneDisplay?(enabled)
  }

  /// Configures the Not-Desk RDP DPI hint (`DesktopScaleFactor`/
  /// `DeviceScaleFactor`) the next native session will request. Harmless to
  /// call unconditionally -- the native side only applies it when phone
  /// display mode is actually enabled for that session.
  public func setNotDeskScaleForNextSession(_ percent: UInt32) {
    configureNotDeskScale?(percent)
  }

  public private(set) var state: RDPConnectionState = .disconnected {
    didSet { onStateChange?(state) }
  }
  public var onStateChange: (@MainActor (RDPConnectionState) -> Void)?
  public private(set) var inputMode: RDPInputMode = .directTouch {
    didSet { onInputModeChange?(inputMode) }
  }
  public var onInputModeChange: (@MainActor (RDPInputMode) -> Void)?
  public private(set) var touchTransport: RDPTouchTransport = .negotiating {
    didSet { onTouchTransportChange?(touchTransport) }
  }
  public var onTouchTransportChange: (@MainActor (RDPTouchTransport) -> Void)?
  public private(set) var lastBookmarkDraft: FreeRDPBookmarkDraft?
  /// Records the requested size and forwards it to the active bridge callback when
  /// supplied. Hosts in mirror mode may ignore the DISP monitor-layout request.
  public private(set) var requestedViewportSize: (width: Int, height: Int)?

  public init(
    certificatePolicy: FreeRDPBookmarkDraft.CertificatePolicy = .prompt,
    /// Overrides the default mode for targets that cannot act on Direct
    /// Touch at all -- e.g. a bridge build with no RDPEI capability
    /// reporting, where Direct Touch would otherwise negotiate forever and
    /// never fall back. Defaults to `.directTouch` everywhere else.
    initialInputMode: RDPInputMode = .directTouch,
    launchSession: SessionLauncher? = nil,
    dismissSession: (@MainActor () -> Void)? = nil,
    toggleKeyboard: (@MainActor () -> Void)? = nil,
    sendShortcut: ShortcutSink? = nil,
    resizeSession: ResizeSink? = nil,
    configurePhoneDisplay: (@MainActor (Bool) -> Void)? = nil,
    configureNotDeskScale: (@MainActor (UInt32) -> Void)? = nil,
    setInputModeOnSession: InputModeSink? = nil,
    setSecureDesktopActiveOnSession: (@MainActor (Bool) -> Void)? = nil,
    pinnedFingerprintLookup: (@MainActor (RDPConnectionProfile) -> String?)? = nil
  ) {
    self.certificatePolicy = certificatePolicy
    self.pinnedFingerprintLookup = pinnedFingerprintLookup
    self.launchSession = launchSession
    self.dismissSession = dismissSession
    self.toggleKeyboardHandler = toggleKeyboard
    self.sendShortcut = sendShortcut
    self.resizeSession = resizeSession
    self.configurePhoneDisplay = configurePhoneDisplay
    self.configureNotDeskScale = configureNotDeskScale
    self.setInputModeOnSession = setInputModeOnSession
    self.setSecureDesktopActiveOnSession = setSecureDesktopActiveOnSession
    self.inputMode = initialInputMode
  }

  public func connect(_ profile: RDPConnectionProfile, password: String) async throws {
    guard state != .connecting && state != .connected else { return }
    generation += 1
    let attempt = generation
    let resolvedCertificatePolicy = pinnedFingerprintLookup?(profile)
      .map { FreeRDPBookmarkDraft.CertificatePolicy.pinnedSHA256($0) } ?? certificatePolicy
    let draft = FreeRDPBookmarkDraft(
      profile: profile,
      password: password,
      certificatePolicy: resolvedCertificatePolicy,
      inputMode: inputMode
    )
    lastBookmarkDraft = draft
    state = .connecting
    touchTransport = .negotiating

    guard draft.isLocalNetworkOnly || draft.isTrustedViaPairing || draft.allowNonLocalHost || certificatePolicy != .prompt else {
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
        case .touchTransport(let transport): self.touchTransport = transport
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
    touchTransport = .negotiating
    dismissSession?()
  }

  /// Sets the preferred mode for the next session. If a session is already
  /// connected, also pushes the change to the live native overlay immediately --
  /// the bridge is responsible for releasing any held buttons/contacts from the
  /// mode being left before it adopts the new one.
  public func setInputMode(_ mode: RDPInputMode) async {
    inputMode = mode
    guard state == .connected else { return }
    setInputModeOnSession?(mode)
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

  public func setSecureDesktopActive(_ active: Bool) async {
    guard state == .connected else { return }
    setSecureDesktopActiveOnSession?(active)
  }
}
