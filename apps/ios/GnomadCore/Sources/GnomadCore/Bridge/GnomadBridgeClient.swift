import Foundation

/// Companion (`gnomadd`) API boundary. Methods take `baseURL`/`token` per
/// call rather than storing them, mirroring `RDPClient.connect(_:password:)`
/// taking its profile per call instead of at construction -- the client
/// itself stays host-agnostic so `CompanionCoordinator` is the only place
/// that needs to know which host profile is active.
@MainActor
public protocol GnomadBridgeClient: AnyObject {
  func health(baseURL: URL) async throws -> Bool
  func pair(baseURL: URL, code: String) async throws -> PairResponse
  func capabilities(baseURL: URL, token: String) async throws -> CapabilitiesResponse
  func displayMode(baseURL: URL, token: String) async throws -> DisplayModeResponse
  func setDisplayMode(baseURL: URL, token: String, mode: DisplayMode) async throws -> DisplayModeResponse
  func prepareDesktopSession(
    baseURL: URL, token: String, width: Int, height: Int
  ) async throws -> DesktopSessionResponse
  func listApps(baseURL: URL, token: String) async throws -> [HostApp]
  func launchApp(baseURL: URL, token: String, id: String) async throws -> LaunchResponse
  func listFiles(baseURL: URL, token: String, path: String?) async throws -> DirectoryListing
  func readFile(baseURL: URL, token: String, path: String) async throws -> TextFileResponse
  func createTerminalSession(
    baseURL: URL, token: String, acknowledgeHostControl: Bool
  ) async throws -> TerminalSession
}
