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
  /// Remote framebuffer request, not the phone's point or pixel dimensions.
  /// Fixed to the modebi-phone account's dedicated portrait session --
  /// deliberately not dynamic, see Track C's separate `/v1/display/mode`
  /// feature for the mirrored-session case. Derived from the iPhone 14's
  /// native pixel resolution (1170x2532 at 3x scale) minus the rounded
  /// display's safe area so the remote desktop doesn't render under the
  /// status bar/home indicator: 44pt top + 34pt bottom = 78pt, * 3x scale =
  /// 234px removed from the height.
  public static let portraitWidth = 1170
  public static let portraitHeight = 2298
  public var host: String
  public var port: Int
  public var username: String
  public var displayName: String
  public var preferredWidth: Int
  public var preferredHeight: Int
  public var security: RDPConnectionSecurity

  public init(
    host: String,
    port: Int = 3389,
    username: String,
    displayName: String,
    preferredWidth: Int = 1179,
    preferredHeight: Int = 2556,
    security: RDPConnectionSecurity = .automatic
  ) {
    self.host = host
    self.port = port
    self.username = username
    self.displayName = displayName
    self.preferredWidth = preferredWidth
    self.preferredHeight = preferredHeight
    self.security = security
  }

  /// Selects a conservative portrait request for older hosts without replacing
  /// explicit saved dimensions. The server may still retain its physical size.
  public init(savedHost: HostProfile) {
    self.init(
      host: savedHost.host,
      port: savedHost.rdpPort,
      username: savedHost.username,
      displayName: savedHost.displayName,
      preferredWidth: savedHost.preferredWidth ?? Self.portraitWidth,
      preferredHeight: savedHost.preferredHeight ?? Self.portraitHeight,
      security: savedHost.security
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
/// This is session state, not a static capability -- `modebid` cannot know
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
  case custom([String])
}
