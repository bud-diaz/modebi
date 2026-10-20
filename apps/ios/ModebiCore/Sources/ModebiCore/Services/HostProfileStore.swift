import Foundation

public enum HostProfileStoreError: Error, Equatable {
  case invalidHost
  case invalidPort(Int)
  case corruptData
}

/// Persists every saved host profile plus which one is active. Never stores
/// passwords or companion tokens; those live in Keychain (see
/// KeychainCredentialStore/CompanionTokenStore), each keyed by profile id
/// independently of the others.
public final class HostProfileStore {
  public static let defaultsKey = "systems.paperweight.modebi.hostProfiles.v2"

  public struct Snapshot: Equatable {
    public var profiles: [HostProfile]
    public var activeProfileID: UUID?

    public init(profiles: [HostProfile] = [], activeProfileID: UUID? = nil) {
      self.profiles = profiles
      self.activeProfileID = activeProfileID
    }
  }

  private struct StoredPayload: Codable {
    var version: Int
    var profiles: [HostProfile]
    var activeProfileID: UUID?
  }

  private let defaults: UserDefaults

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  public func load() throws -> Snapshot {
    guard let data = defaults.data(forKey: Self.defaultsKey) else { return Snapshot() }
    do {
      let payload = try JSONDecoder().decode(StoredPayload.self, from: data)
      return Snapshot(profiles: payload.profiles, activeProfileID: payload.activeProfileID)
    } catch {
      throw HostProfileStoreError.corruptData
    }
  }

  public func save(_ snapshot: Snapshot) throws {
    var normalized: [HostProfile] = []
    for profile in snapshot.profiles {
      let trimmedHost = profile.host.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedHost.isEmpty else { throw HostProfileStoreError.invalidHost }
      guard (1...65535).contains(profile.rdpPort) else {
        throw HostProfileStoreError.invalidPort(profile.rdpPort)
      }
      if let bridgePort = profile.bridgePort, !(1...65535).contains(bridgePort) {
        throw HostProfileStoreError.invalidPort(bridgePort)
      }
      var copy = profile
      copy.host = trimmedHost
      let trimmedTailscaleHost = profile.tailscaleHost?.trimmingCharacters(in: .whitespacesAndNewlines)
      copy.tailscaleHost = (trimmedTailscaleHost?.isEmpty ?? true) ? nil : trimmedTailscaleHost
      normalized.append(copy)
    }
    let payload = StoredPayload(version: 2, profiles: normalized, activeProfileID: snapshot.activeProfileID)
    let data = try JSONEncoder().encode(payload)
    defaults.set(data, forKey: Self.defaultsKey)
  }

  public func clear() {
    defaults.removeObject(forKey: Self.defaultsKey)
  }
}
