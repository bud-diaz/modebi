import Foundation

/// Scripted `GnomadBridgeClient` test double, same shape as `FakeRDPClient`:
/// callers set up a `Result` per call, then assert on the recorded
/// arguments afterward.
public final class FakeGnomadBridgeClient: GnomadBridgeClient {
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
  public var desktopSessionResult: Result<DesktopSessionResponse, Error> = .success(
    DesktopSessionResponse(
      status: "ready",
      mode: .primaryMirror,
      sourceWidth: 1920,
      sourceHeight: 1080,
      streamWidth: 720,
      streamHeight: 1560,
      expiresAt: "2026-01-01T00:00:30Z"
    )
  )
  public var listAppsResult: Result<[HostApp], Error> = .success([])
  public var launchAppResult: Result<LaunchResponse, Error> = .success(
    LaunchResponse(status: "launched", appId: "fake.app")
  )
  public var listFilesResult: Result<DirectoryListing, Error> = .success(
    DirectoryListing(path: "/home/bud", entries: [])
  )
  public var readFileResult: Result<TextFileResponse, Error> = .success(
    TextFileResponse(path: "/home/bud/fake.txt", content: "fake contents", size: 13)
  )
  public var createTerminalSessionResult: Result<TerminalSession, Error> = .success(
    TerminalSession(id: UUID(), streamPath: "/v1/terminal/sessions/fake/stream")
  )

  public private(set) var pairedCodes: [String] = []
  public private(set) var launchedAppIDs: [String] = []
  public private(set) var capturedTokens: [String] = []
  public private(set) var listedPaths: [String?] = []
  public private(set) var readPaths: [String] = []
  public private(set) var terminalAcknowledgements: [Bool] = []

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

  public var displayModeResult: Result<DisplayModeResponse, Error> = .success(
    DisplayModeResponse(status: "ready", mode: .phone)
  )
  public var setDisplayModeResult: Result<DisplayModeResponse, Error> = .success(
    DisplayModeResponse(status: "ready", mode: .phone)
  )
  public private(set) var requestedDisplayModes: [DisplayMode] = []
  public private(set) var requestedDesktopSessions: [DesktopSessionRequest] = []
  public private(set) var displayModePollCount = 0
  public var displayModePollResults: [DisplayModeResponse] = []

  public func displayMode(baseURL: URL, token: String) async throws -> DisplayModeResponse {
    capturedTokens.append(token)
    displayModePollCount += 1
    if !displayModePollResults.isEmpty { return displayModePollResults.removeFirst() }
    return try displayModeResult.get()
  }

  public func setDisplayMode(baseURL: URL, token: String, mode: DisplayMode) async throws -> DisplayModeResponse {
    capturedTokens.append(token)
    requestedDisplayModes.append(mode)
    return try setDisplayModeResult.get()
  }

  public func prepareDesktopSession(
    baseURL: URL, token: String, width: Int, height: Int
  ) async throws -> DesktopSessionResponse {
    capturedTokens.append(token)
    requestedDesktopSessions.append(
      DesktopSessionRequest(mode: .primaryMirror, width: width, height: height)
    )
    return try desktopSessionResult.get()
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

  public func listFiles(baseURL: URL, token: String, path: String?) async throws -> DirectoryListing {
    capturedTokens.append(token)
    listedPaths.append(path)
    return try listFilesResult.get()
  }

  public func readFile(baseURL: URL, token: String, path: String) async throws -> TextFileResponse {
    capturedTokens.append(token)
    readPaths.append(path)
    return try readFileResult.get()
  }

  public func createTerminalSession(
    baseURL: URL, token: String, acknowledgeHostControl: Bool
  ) async throws -> TerminalSession {
    capturedTokens.append(token)
    terminalAcknowledgements.append(acknowledgeHostControl)
    return try createTerminalSessionResult.get()
  }
}
