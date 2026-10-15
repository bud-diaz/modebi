import Foundation

/// Scripted `ModebiBridgeClient` test double, same shape as `FakeRDPClient`:
/// callers set up a `Result` per call, then assert on the recorded
/// arguments afterward.
public final class FakeModebiBridgeClient: ModebiBridgeClient {
  public enum ScriptedFailure: Error, Equatable {
    case requested
  }

  public var healthResult: Result<Bool, Error> = .success(true)
  public var pairResult: Result<PairResponse, Error> = .success(
    PairResponse(token: "fake-token", tokenType: "Bearer")
  )
  public var capabilitiesResult: Result<CapabilitiesResponse, Error> = .success(
    CapabilitiesResponse(
      appDiscovery: true,
      appLaunch: "supported",
      files: "read_only",
      terminal: "supported",
      sessionControl: "unsupported"
    )
  )
  public var listAppsResult: Result<[HostApp], Error> = .success([])
  public var launchAppResult: Result<LaunchResponse, Error> = .success(
    LaunchResponse(status: "launched", appId: "fake.app")
  )

  public private(set) var pairedCodes: [String] = []
  public private(set) var launchedAppIDs: [String] = []
  public private(set) var capturedTokens: [String] = []

  public init() {}

  public func health(baseURL: URL) async throws -> Bool {
    try healthResult.get()
  }

  public func pair(baseURL: URL, code: String) async throws -> PairResponse {
    pairedCodes.append(code)
    return try pairResult.get()
  }

  public func capabilities(baseURL: URL, token: String) async throws -> CapabilitiesResponse {
    capturedTokens.append(token)
    return try capabilitiesResult.get()
  }

  public func listApps(baseURL: URL, token: String) async throws -> [HostApp] {
    capturedTokens.append(token)
    return try listAppsResult.get()
  }

  public func launchApp(baseURL: URL, token: String, id: String) async throws -> LaunchResponse {
    capturedTokens.append(token)
    launchedAppIDs.append(id)
    return try launchAppResult.get()
  }
}
