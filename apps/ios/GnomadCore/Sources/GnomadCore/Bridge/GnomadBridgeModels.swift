import Foundation

/// Mirrors `PairRequest` in `shared/api/gnomad-openapi.yaml`.
public struct PairRequest: Codable, Equatable, Sendable {
  public var code: String

  public init(code: String) {
    self.code = code
  }
}

/// Mirrors `PairResponse`.
public struct PairResponse: Codable, Equatable, Sendable {
  public var token: String
  public var tokenType: String
  public var desktopServer: PairDesktopServerResponse?

  public init(token: String, tokenType: String, desktopServer: PairDesktopServerResponse? = nil) {
    self.token = token
    self.tokenType = tokenType
    self.desktopServer = desktopServer
  }
}

/// Per-device RDP credentials and certificate identity returned by gnomadd.
public struct PairDesktopServerResponse: Codable, Equatable, Sendable {
  public var port: Int
  public var username: String
  public var password: String
  public var certFingerprint: String

  public init(port: Int, username: String, password: String, certFingerprint: String) {
    self.port = port
    self.username = username
    self.password = password
    self.certFingerprint = certFingerprint
  }
}

public enum HostPlatform: String, Codable, Equatable, Sendable {
  case linux
  case windows
}

/// Mirrors `host/gnomadd/src/lib.rs`'s `CapabilitiesResponse`
/// (`serde(rename_all = "camelCase")`, so these property names already
/// match the wire format with no custom `CodingKeys`).
public struct CapabilitiesResponse: Codable, Equatable, Sendable {
  public var appDiscovery: Bool
  public var appLaunch: String
  public var files: String
  public var terminal: String
  public var sessionControl: String
  public var displayMode: String
  /// Whether Not-Desk may rotate the host's primary monitor instead of
  /// extending. Absent on older hosts, so it defaults to "unsupported".
  public var displayRotate: String
  public var desktopServer: String
  public var platform: HostPlatform
  /// Live, not a capability: whether the secure desktop (UAC consent
  /// prompt, Win+L lock screen) is currently blocking capture on the
  /// active desktop-server connection. Absent on hosts predating this
  /// field (and always `false` on Linux) -- defaults to `false` so an
  /// older host never falsely reports a block that doesn't exist there.
  public var secureDesktopActive: Bool

  private enum CodingKeys: String, CodingKey {
    case appDiscovery, appLaunch, files, terminal, sessionControl, displayMode, displayRotate, desktopServer,
      platform, secureDesktopActive
  }

  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    appDiscovery = try values.decode(Bool.self, forKey: .appDiscovery)
    appLaunch = try values.decode(String.self, forKey: .appLaunch)
    files = try values.decode(String.self, forKey: .files)
    terminal = try values.decode(String.self, forKey: .terminal)
    sessionControl = try values.decode(String.self, forKey: .sessionControl)
    displayMode = try values.decodeIfPresent(String.self, forKey: .displayMode) ?? "unsupported"
    displayRotate = try values.decodeIfPresent(String.self, forKey: .displayRotate) ?? "unsupported"
    desktopServer = try values.decodeIfPresent(String.self, forKey: .desktopServer) ?? "unsupported"
    platform = try values.decodeIfPresent(HostPlatform.self, forKey: .platform) ?? .linux
    secureDesktopActive = try values.decodeIfPresent(Bool.self, forKey: .secureDesktopActive) ?? false
  }

  public init(
    appDiscovery: Bool, appLaunch: String, files: String, terminal: String, sessionControl: String,
    displayMode: String = "unsupported", desktopServer: String = "unsupported", platform: HostPlatform = .linux,
    secureDesktopActive: Bool = false, displayRotate: String = "unsupported"
  ) {
    self.displayMode = displayMode
    self.displayRotate = displayRotate
    self.desktopServer = desktopServer
    self.platform = platform
    self.secureDesktopActive = secureDesktopActive
    self.appDiscovery = appDiscovery
    self.appLaunch = appLaunch
    self.files = files
    self.terminal = terminal
    self.sessionControl = sessionControl
  }
}

public enum DesktopSessionMode: String, Codable, Equatable, Sendable {
  case primaryMirror = "primary_mirror"
}

/// Mirrors `DesktopSessionRequest` in `shared/api/gnomad-openapi.yaml`.
public struct DesktopSessionRequest: Codable, Equatable, Sendable {
  public var mode: DesktopSessionMode
  public var width: Int
  public var height: Int

  public init(mode: DesktopSessionMode, width: Int, height: Int) {
    self.mode = mode
    self.width = width
    self.height = height
  }
}

/// Mirrors `DesktopSessionResponse`.
public struct DesktopSessionResponse: Codable, Equatable, Sendable {
  public var status: String
  public var mode: DesktopSessionMode
  public var sourceWidth: Int
  public var sourceHeight: Int
  public var streamWidth: Int
  public var streamHeight: Int
  /// RFC-3339 timestamp supplied by the host; retained verbatim for display
  /// and expiry comparisons by the session coordinator introduced later.
  public var expiresAt: String

  public init(
    status: String,
    mode: DesktopSessionMode,
    sourceWidth: Int,
    sourceHeight: Int,
    streamWidth: Int,
    streamHeight: Int,
    expiresAt: String
  ) {
    self.status = status
    self.mode = mode
    self.sourceWidth = sourceWidth
    self.sourceHeight = sourceHeight
    self.streamWidth = streamWidth
    self.streamHeight = streamHeight
    self.expiresAt = expiresAt
  }
}

public enum DisplayMode: String, Codable, Sendable {
  case phone, mirror
  /// The host's single primary monitor is temporarily rotated to portrait.
  case rotate
}

public struct DisplayModeRequest: Codable, Equatable, Sendable {
  public var mode: DisplayMode
  public init(mode: DisplayMode) { self.mode = mode }
}

public struct DisplayModeResponse: Codable, Equatable, Sendable {
  public var status: String
  public var mode: DisplayMode
  public var reason: String?

  public init(status: String, mode: DisplayMode, reason: String? = nil) {
    self.status = status
    self.mode = mode
    self.reason = reason
  }
}

/// Mirrors `LaunchResponse`.
public struct LaunchResponse: Codable, Equatable, Sendable {
  public var status: String
  public var appId: String

  public init(status: String, appId: String) {
    self.status = status
    self.appId = appId
  }
}

/// Mirrors `ReadFileRequest`.
public struct ReadFileRequest: Codable, Equatable, Sendable {
  public var path: String

  public init(path: String) {
    self.path = path
  }
}

/// Mirrors `host/gnomadd/src/files.rs`'s `FileEntry`.
public struct FileEntry: Codable, Equatable, Sendable, Identifiable {
  public var name: String
  public var path: String
  public var kind: String
  public var size: Int?

  public var id: String { path }

  public init(name: String, path: String, kind: String, size: Int? = nil) {
    self.name = name
    self.path = path
    self.kind = kind
    self.size = size
  }
}

/// Mirrors `host/gnomadd/src/files.rs`'s `DirectoryListing`.
public struct DirectoryListing: Codable, Equatable, Sendable {
  public var path: String
  public var entries: [FileEntry]

  public init(path: String, entries: [FileEntry]) {
    self.path = path
    self.entries = entries
  }
}

/// Mirrors `host/gnomadd/src/files.rs`'s `TextFile` (named `TextFileResponse`
/// in `shared/api/gnomad-openapi.yaml`'s schema).
public struct TextFileResponse: Codable, Equatable, Sendable {
  public var path: String
  public var content: String
  public var size: Int

  public init(path: String, content: String, size: Int) {
    self.path = path
    self.content = content
    self.size = size
  }
}

/// Mirrors `CreateTerminalRequest`.
public struct CreateTerminalRequest: Codable, Equatable, Sendable {
  public var acknowledgeHostControl: Bool

  public init(acknowledgeHostControl: Bool) {
    self.acknowledgeHostControl = acknowledgeHostControl
  }
}

/// Mirrors `host/gnomadd/src/terminal.rs`'s `TerminalSession`.
public struct TerminalSession: Codable, Equatable, Sendable {
  public var id: UUID
  public var streamPath: String

  public init(id: UUID, streamPath: String) {
    self.id = id
    self.streamPath = streamPath
  }
}
