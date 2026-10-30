import Foundation

public enum RDPConnectionSecurity: Int, CaseIterable, Equatable, Sendable, Codable, Identifiable {
  case automatic = 0
  case rdp = 1
  case tls = 2
  case nla = 3

  public var id: Int { rawValue }

  public var title: String {
    switch self {
    case .automatic: "Automatic"
    case .rdp: "RDP"
    case .tls: "TLS"
    case .nla: "NLA"
    }
  }
}

public struct RDPConnectionProfile: Equatable, Sendable, Codable {
  /// Last-resort remote framebuffer request for a saved host with no
  /// explicit size, used only when no live on-device viewport metrics are
  /// available to `init(savedHost:viewerPixelSize:)` -- this package has no
  /// UIKit (it's exercised on Linux, see `PortraitProfileTests`), so it
  /// cannot measure the real screen/safe-area/toolbar itself. Real callers
  /// on-device (`GnomadUI`'s `GnomadAppState`) always pass `viewerPixelSize`
  /// instead. Value kept as the iPhone 14's own native pixel resolution
  /// (1170x2532 at 3x scale) minus a conservative safe-area/toolbar
  /// allowance, purely as a plausible fallback -- not a claim about any
  /// particular device.
  public static let fallbackPortraitWidth = 1170
  public static let fallbackPortraitHeight = 2298
  /// The originating `HostProfile.id`, carried forward so
  /// `FreeRDPAdapter.connect()` can look up a companion-pairing-pinned
  /// certificate fingerprint (`CompanionCertificatePinStore`) for this exact
  /// saved host. `nil` for profiles with no saved host behind them (e.g.
  /// ad-hoc test fixtures), which simply skip pin lookup.
  public var id: UUID?
  public var host: String
  public var port: Int
  public var username: String
  public var displayName: String
  public var preferredWidth: Int
  public var preferredHeight: Int
  public var security: RDPConnectionSecurity
  /// Whether the companion (`gnomadd`) has a valid paired token for this
  /// exact saved host profile, re-checked by `GnomadAppState` right before
  /// connecting -- lets `FreeRDPAdapter.connect()` trust a host that doesn't
  /// match the local/VPN scope's IP-range/suffix patterns (e.g. a bare LAN
  /// hostname) because the user already proved intentional, local control of
  /// it via the pairing code exchange, not because of what the string looks
  /// like.
  public var isTrustedViaPairing: Bool
  /// The user's explicit per-host opt-in to connect outside the local/VPN
  /// scope (`HostProfile.allowNonLocalHost`).
  public var allowNonLocalHost: Bool

  public init(
    id: UUID? = nil,
    host: String,
    port: Int = 3389,
    username: String,
    displayName: String,
    preferredWidth: Int = 1179,
    preferredHeight: Int = 2556,
    security: RDPConnectionSecurity = .automatic,
    isTrustedViaPairing: Bool = false,
    allowNonLocalHost: Bool = false
  ) {
    self.id = id
    self.host = host
    self.port = port
    self.username = username
    self.displayName = displayName
    self.preferredWidth = preferredWidth
    self.preferredHeight = preferredHeight
    self.security = security
    self.isTrustedViaPairing = isTrustedViaPairing
    self.allowNonLocalHost = allowNonLocalHost
  }

  /// Selects a portrait request for hosts without an explicit saved size,
  /// never replacing explicit saved dimensions. The server may still retain
  /// its physical size.
  ///
  /// - Parameter viewerPixelSize: the actual on-screen viewer's size in
  ///   physical pixels -- i.e. the live device screen minus the session
  ///   toolbar and safe-area insets, matching
  ///   `RDPSessionViewController.mm`'s own `gnomadViewerFrame` on the native
  ///   side. UIKit-only callers (`GnomadUI`) should always pass this so the
  ///   requested framebuffer matches whichever device is actually connected;
  ///   omitted only by this package's own Linux tests and any caller with no
  ///   live view hierarchy yet, which fall back to `fallbackPortraitWidth`/
  ///   `fallbackPortraitHeight`.
  /// - Parameter resolvedHost: overrides `savedHost.host` for this one
  ///   attempt without mutating the saved profile -- used when a reachability
  ///   probe fell back to `savedHost.tailscaleHost` (spec 0.9: the actual
  ///   connection target must match what the app told the user it found).
  /// - Parameter isTrustedViaPairing: see the stored property's doc comment.
  public init(
    savedHost: HostProfile,
    viewerPixelSize: (width: Int, height: Int)? = nil,
    resolvedHost: String? = nil,
    isTrustedViaPairing: Bool = false
  ) {
    self.init(
      id: savedHost.id,
      host: resolvedHost ?? savedHost.host,
      port: savedHost.rdpPort,
      username: savedHost.username,
      displayName: savedHost.displayName,
      preferredWidth: savedHost.preferredWidth ?? viewerPixelSize?.width ?? Self.fallbackPortraitWidth,
      preferredHeight: savedHost.preferredHeight ?? viewerPixelSize?.height ?? Self.fallbackPortraitHeight,
      security: savedHost.security,
      isTrustedViaPairing: isTrustedViaPairing,
      allowNonLocalHost: savedHost.allowNonLocalHost ?? false
    )
  }
}

public enum RDPConnectionState: Equatable, Sendable {
  case disconnected
  case connecting
  case connected
  case reconnecting
  case failed(message: String)
}

/// Which input transport a live (or about-to-start) RDP session should prefer.
/// `directTouch` is the default everywhere: every direct `UITouch` is sent as a
/// native RDPEI contact when the channel negotiates, falling back to absolute
/// mouse emulation (never relative movement) when it doesn't. `mouseCompatibility`
/// is the separate, explicit opt-in that keeps the legacy relative pointer/
/// click/drag/wheel behavior for apps or hosts that don't handle touch well.
public enum RDPInputMode: String, CaseIterable, Identifiable, Sendable, Codable {
  case directTouch
  case mouseCompatibility

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .directTouch: "Direct Touch"
    case .mouseCompatibility: "Mouse Compatibility"
    }
  }

  public var systemImage: String {
    switch self {
    case .directTouch: "hand.tap"
    case .mouseCompatibility: "rectangle.and.hand.point.up.left"
    }
  }
}

/// What the negotiated RDP session actually offers for direct-finger input, as
/// reported by the native bridge after the RDPEI channel attempts to connect.
/// This is session state, not a static capability -- `gnomadd` cannot know
/// what a particular RDP server will negotiate, so this always starts at
/// `.negotiating` and is only ever set by the live bridge callback.
public enum RDPTouchTransport: Equatable, Sendable {
  case negotiating
  case nativeRDPEI(version: Int, features: Int)
  case absoluteMouseFallback(reason: String)
  case unavailable(reason: String)

  public var isNative: Bool {
    if case .nativeRDPEI = self { return true }
    return false
  }

  /// Short label for the live session's mode control. Deliberately never claims
  /// multi-touch/native behavior while on the fallback or unavailable paths.
  public func statusTitle(for mode: RDPInputMode) -> String {
    switch mode {
    case .mouseCompatibility:
      return RDPInputMode.mouseCompatibility.title
    case .directTouch:
      switch self {
      case .negotiating: return "Direct Touch · Negotiating"
      case .nativeRDPEI: return "Direct Touch"
      case .absoluteMouseFallback: return "Direct Touch · Mouse fallback"
      case .unavailable: return "Direct Touch · Unavailable"
      }
    }
  }
}

public enum RDPKeyboardShortcut: Equatable, Sendable {
  case escape
  case tab
  case enter
  case arrowUp
  case arrowDown
  case arrowLeft
  case arrowRight
  case ctrlAltDelete
  case superShiftLeft
  case superShiftRight
  case custom([String])
}
