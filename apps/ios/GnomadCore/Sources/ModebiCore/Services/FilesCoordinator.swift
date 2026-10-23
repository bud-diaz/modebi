import Foundation
import Observation

/// Read-only companion Files access -- `/v1/files`/`/v1/files/read`.
/// Stateless beyond `lastError`; `FilesBrowserView` owns the current path/
/// navigation stack itself since that's view-navigation state, not
/// companion-connection state.
@Observable
@MainActor
public final class FilesCoordinator {
  public private(set) var lastError: ModebiBridgeError?

  @ObservationIgnored private let client: ModebiBridgeClient
  @ObservationIgnored private let tokenStore: CompanionTokenStore

  public init(client: ModebiBridgeClient, tokenStore: CompanionTokenStore) {
    self.client = client
    self.tokenStore = tokenStore
  }

  public func listFiles(path: String?, host profile: HostProfile) async -> DirectoryListing? {
    lastError = nil
    guard let baseURL = profile.companionBaseURL,
          let token = try? tokenStore.readToken(for: profile.id)
    else {
      lastError = .network("Not paired with a companion host.")
      return nil
    }
    do {
      return try await client.listFiles(baseURL: baseURL, token: token, path: path)
    } catch {
      lastError = ModebiBridgeError.wrapping(error)
      return nil
    }
  }

  public func readFile(path: String, host profile: HostProfile) async -> TextFileResponse? {
    lastError = nil
    guard let baseURL = profile.companionBaseURL,
          let token = try? tokenStore.readToken(for: profile.id)
    else {
      lastError = .network("Not paired with a companion host.")
      return nil
    }
    do {
      return try await client.readFile(baseURL: baseURL, token: token, path: path)
    } catch {
      lastError = ModebiBridgeError.wrapping(error)
      return nil
    }
  }
}
