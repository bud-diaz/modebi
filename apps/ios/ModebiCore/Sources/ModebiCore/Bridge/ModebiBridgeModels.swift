import Foundation

/// Mirrors `PairRequest` in `shared/api/modebi-openapi.yaml`.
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

  public init(token: String, tokenType: String) {
    self.token = token
    self.tokenType = tokenType
  }
}

/// Mirrors `host/modebid/src/lib.rs`'s `CapabilitiesResponse`
/// (`serde(rename_all = "camelCase")`, so these property names already
/// match the wire format with no custom `CodingKeys`).
public struct CapabilitiesResponse: Codable, Equatable, Sendable {
  public var appDiscovery: Bool
  public var appLaunch: String
  public var files: String
  public var terminal: String
  public var sessionControl: String
  public var displayMode: String

  private enum CodingKeys: String, CodingKey {
    case appDiscovery, appLaunch, files, terminal, sessionControl, displayMode
  }

  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    appDiscovery = try values.decode(Bool.self, forKey: .appDiscovery)
    appLaunch = try values.decode(String.self, forKey: .appLaunch)
    files = try values.decode(String.self, forKey: .files)
    terminal = try values.decode(String.self, forKey: .terminal)
    sessionControl = try values.decode(String.self, forKey: .sessionControl)
    displayMode = try values.decodeIfPresent(String.self, forKey: .displayMode) ?? "unsupported"
  }

  public init(appDiscovery: Bool, appLaunch: String, files: String, terminal: String, sessionControl: String, displayMode: String = "unsupported") {
    self.displayMode = displayMode
    self.appDiscovery = appDiscovery
    self.appLaunch = appLaunch
    self.files = files
    self.terminal = terminal
    self.sessionControl = sessionControl
  }
}

public enum DisplayMode: String, Codable, Sendable {
  case phone, mirror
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

/// Mirrors `host/modebid/src/files.rs`'s `FileEntry`.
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

/// Mirrors `host/modebid/src/files.rs`'s `DirectoryListing`.
public struct DirectoryListing: Codable, Equatable, Sendable {
  public var path: String
  public var entries: [FileEntry]

  public init(path: String, entries: [FileEntry]) {
    self.path = path
    self.entries = entries
  }
}

/// Mirrors `host/modebid/src/files.rs`'s `TextFile` (named `TextFileResponse`
/// in `shared/api/modebi-openapi.yaml`'s schema).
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

/// Mirrors `host/modebid/src/terminal.rs`'s `TerminalSession`.
public struct TerminalSession: Codable, Equatable, Sendable {
  public var id: UUID
  public var streamPath: String

  public init(id: UUID, streamPath: String) {
    self.id = id
    self.streamPath = streamPath
  }
}
