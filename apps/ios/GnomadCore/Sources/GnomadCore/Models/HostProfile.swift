import Foundation

public struct HostProfile: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var displayName: String
  public var host: String
  /// Defaults to Linux when decoding profiles from before platform awareness.
  public var hostPlatform: HostPlatform?
  /// Optional secondary address (typically a Tailscale `100.x` IP) tried
  /// automatically when `host` is unreachable; absent in older saved profiles.
  public var tailscaleHost: String?
  public var rdpPort: Int
  public var username: String
  public var security: RDPConnectionSecurity
  public var bridgePort: Int?
  /// Optional remote framebuffer preference; absent in older saved profiles.
  public var preferredWidth: Int?
  public var preferredHeight: Int?
  /// Optional so profiles saved by older versions continue decoding unchanged.
  public var phoneDisplayEnabled: Bool?
  /// Explicit per-host opt-in to connect outside the local/VPN scope (see
  /// `FreeRDPBookmarkDraft.isLocalNetworkOnly`). Optional so profiles saved by
  /// older versions continue decoding with the override off.
  public var allowNonLocalHost: Bool?
  /// The chosen Not-Desk portrait aspect ratio for this host. Optional so
  /// profiles saved by older versions continue decoding; read it as
  /// `notDeskPortraitPreset ?? .defaultPreset`. Independent of
  /// `preferredWidth`/`preferredHeight`, which stay ordinary Desktop RDP's.
  public var notDeskPortraitPreset: NotDeskPortraitPreset?
  /// Extend (virtual display) or rotate the primary monitor. Optional so
  /// profiles saved by older versions decode as `.extend`.
  public var notDeskMethod: NotDeskMethod?
  /// The RDP-negotiated UI scale ("DPI hint") Not-Desk requests from the
  /// host. Optional so profiles saved by older versions continue decoding;
  /// read it as `notDeskScale ?? .defaultScale`.
  public var notDeskScale: NotDeskScale?
  /// A fine-tuned percent within `notDeskScale`'s `fineTuneRange`, chosen via
  /// Setup's slider. Optional: nil means "use the preset's own base value"
  /// (the slider's minimum) -- true for profiles saved before this existed
  /// and for any profile that hasn't been fine-tuned yet.
  public var notDeskScaleFineTunePercent: UInt32?

  public init(
    id: UUID = UUID(),
    displayName: String,
    host: String,
    hostPlatform: HostPlatform? = nil,
    tailscaleHost: String? = nil,
    rdpPort: Int = 3389,
    username: String,
    security: RDPConnectionSecurity = .automatic,
    bridgePort: Int? = nil,
    preferredWidth: Int? = nil,
    preferredHeight: Int? = nil,
    phoneDisplayEnabled: Bool? = nil,
    allowNonLocalHost: Bool? = nil,
    notDeskPortraitPreset: NotDeskPortraitPreset? = nil,
    notDeskMethod: NotDeskMethod? = nil,
    notDeskScale: NotDeskScale? = nil,
    notDeskScaleFineTunePercent: UInt32? = nil
  ) {
    self.id = id
    self.displayName = displayName
    self.host = host
    self.hostPlatform = hostPlatform
    self.tailscaleHost = tailscaleHost
    self.rdpPort = rdpPort
    self.username = username
    self.security = security
    self.bridgePort = bridgePort
    self.preferredWidth = preferredWidth
    self.preferredHeight = preferredHeight
    self.phoneDisplayEnabled = phoneDisplayEnabled
    self.allowNonLocalHost = allowNonLocalHost
    self.notDeskPortraitPreset = notDeskPortraitPreset
    self.notDeskMethod = notDeskMethod
    self.notDeskScale = notDeskScale
    self.notDeskScaleFineTunePercent = notDeskScaleFineTunePercent
  }
}

extension HostProfile {
  /// Companion (`gnomadd`) base URL derived from `host`/`bridgePort`,
  /// falling back to `gnomadd`'s documented default port (see
  /// `docs/security.md`). `nil` only if `host` can't form a valid URL
  /// authority (e.g. empty string).
  public var companionBaseURL: URL? {
    var components = URLComponents()
    components.scheme = "http"
    components.host = host
    components.port = bridgePort ?? 8765
    return components.url
  }
}
