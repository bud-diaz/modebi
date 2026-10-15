import Foundation

/// Companion (`modebid`) API boundary. Methods take `baseURL`/`token` per
/// call rather than storing them, mirroring `RDPClient.connect(_:password:)`
/// taking its profile per call instead of at construction -- the client
/// itself stays host-agnostic so `CompanionCoordinator` is the only place
/// that needs to know which host profile is active.
@MainActor
public protocol ModebiBridgeClient: AnyObject {
  func health(baseURL: URL) async throws -> Bool
  func pair(baseURL: URL, code: String) async throws -> PairResponse
  func capabilities(baseURL: URL, token: String) async throws -> CapabilitiesResponse
  func listApps(baseURL: URL, token: String) async throws -> [HostApp]
  func launchApp(baseURL: URL, token: String, id: String) async throws -> LaunchResponse
}
