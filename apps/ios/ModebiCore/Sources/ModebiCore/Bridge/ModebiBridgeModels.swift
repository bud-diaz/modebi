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

  public init(appDiscovery: Bool, appLaunch: String, files: String, terminal: String, sessionControl: String) {
    self.appDiscovery = appDiscovery
    self.appLaunch = appLaunch
    self.files = files
    self.terminal = terminal
    self.sessionControl = sessionControl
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
