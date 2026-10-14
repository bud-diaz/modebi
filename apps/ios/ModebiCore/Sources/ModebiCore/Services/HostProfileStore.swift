import Foundation

public enum HostProfileStoreError: Error, Equatable {
  case invalidHost
  case invalidPort(Int)
  case corruptData
}

/// Persists the single MVP host profile. Never stores passwords or tokens;
/// those live in Keychain (see KeychainCredentialStore).
public final class HostProfileStore {
  public static let defaultsKey = "systems.paperweight.modebi.hostProfile.v1"

  private struct StoredPayload: Codable {
    var version: Int
    var profile: HostProfile
  }

  private let defaults: UserDefaults

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  public func load() throws -> HostProfile? {
    guard let data = defaults.data(forKey: Self.defaultsKey) else { return nil }
    do {
      return try JSONDecoder().decode(StoredPayload.self, from: data).profile
    } catch {
      throw HostProfileStoreError.corruptData
    }
  }

  public func save(_ profile: HostProfile) throws {
    let trimmedHost = profile.host.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedHost.isEmpty else { throw HostProfileStoreError.invalidHost }
    guard (1...65535).contains(profile.rdpPort) else {
      throw HostProfileStoreError.invalidPort(profile.rdpPort)
    }
    if let bridgePort = profile.bridgePort, !(1...65535).contains(bridgePort) {
      throw HostProfileStoreError.invalidPort(bridgePort)
    }

    var normalized = profile
    normalized.host = trimmedHost
    let payload = StoredPayload(version: 1, profile: normalized)
    let data = try JSONEncoder().encode(payload)
    defaults.set(data, forKey: Self.defaultsKey)
  }

  public func clear() {
    defaults.removeObject(forKey: Self.defaultsKey)
  }
}
