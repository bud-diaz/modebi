import Foundation
import Observation

/// Orchestrates pairing/app-discovery/launch against `modebid`, parallel to
/// how `ConnectionCoordinator` orchestrates `RDPClient`. Host profile is
/// passed per call (not stored) for the same reason `ConnectionCoordinator`
/// takes its profile in `connect(_:password:)` rather than at construction:
/// the coordinator is a singleton for the app's lifetime, but the MVP's one
/// host profile can be replaced during onboarding.
@Observable
@MainActor
public final class CompanionCoordinator {
  public private(set) var isPaired = false
  public private(set) var hostApps: [HostApp] = []
  public private(set) var capabilities: CapabilitiesResponse?
  public private(set) var lastError: ModebiBridgeError?

  @ObservationIgnored private let client: ModebiBridgeClient
  @ObservationIgnored private let tokenStore: CompanionTokenStore

  public init(client: ModebiBridgeClient, tokenStore: CompanionTokenStore) {
    self.client = client
    self.tokenStore = tokenStore
  }

  /// Call once at startup (after `HostProfileStore.load()`) so a token
  /// saved in a previous launch is reflected without re-pairing.
  public func restoreSavedPairing(for profile: HostProfile) {
    isPaired = (try? tokenStore.readToken(for: profile.id)) != nil
  }

  public func pair(code: String, host profile: HostProfile) async {
    lastError = nil
    guard let baseURL = profile.companionBaseURL else {
      lastError = .network("This host profile doesn't have a valid companion address.")
      return
    }
    do {
      let response = try await client.pair(baseURL: baseURL, code: code)
      try tokenStore.saveToken(response.token, for: profile.id)
      isPaired = true
      await refreshApps(for: profile)
    } catch {
      isPaired = false
      lastError = Self.bridgeError(error)
    }
  }

  public func refreshApps(for profile: HostProfile) async {
    guard let baseURL = profile.companionBaseURL,
          let token = try? tokenStore.readToken(for: profile.id)
    else { return }
    do {
      capabilities = try await client.capabilities(baseURL: baseURL, token: token)
      hostApps = try await client.listApps(baseURL: baseURL, token: token)
    } catch {
      lastError = Self.bridgeError(error)
    }
  }

  @discardableResult
  public func launchApp(_ app: HostApp, host profile: HostProfile) async -> Bool {
    guard let baseURL = profile.companionBaseURL,
          let token = try? tokenStore.readToken(for: profile.id)
    else {
      lastError = .network("Not paired with a companion host.")
      return false
    }
    do {
      _ = try await client.launchApp(baseURL: baseURL, token: token, id: app.id)
      return true
    } catch {
      lastError = Self.bridgeError(error)
      return false
    }
  }

  private static func bridgeError(_ error: Error) -> ModebiBridgeError {
    (error as? ModebiBridgeError) ?? .network(error.localizedDescription)
  }
}
