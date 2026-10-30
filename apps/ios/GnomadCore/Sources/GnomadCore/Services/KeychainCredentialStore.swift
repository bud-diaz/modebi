import Foundation

public enum KeychainCredentialStoreError: Error, Equatable {
  case missingCredential
}

/// Stores the single MVP RDP password in Keychain, never in `HostProfile`,
/// `UserDefaults`, shell arguments, or logs.
public final class KeychainCredentialStore {
  public static let service = "systems.paperweight.gnomad.rdp"

  private let access: KeychainAccessing

  public init(access: KeychainAccessing) {
    self.access = access
  }

  public func savePassword(_ password: String, for profileID: UUID) throws {
    try access.save(
      account: profileID.uuidString,
      service: Self.service,
      data: Data(password.utf8)
    )
  }

  public func readPassword(for profileID: UUID) throws -> String {
    guard let data = try access.read(account: profileID.uuidString, service: Self.service),
          let password = String(data: data, encoding: .utf8)
    else {
      throw KeychainCredentialStoreError.missingCredential
    }
    return password
  }

  public func deletePassword(for profileID: UUID) throws {
    try access.delete(account: profileID.uuidString, service: Self.service)
  }

  /// Call when a saved host profile is replaced. Deletes the old credential
  /// only if the profile's identity actually changed.
  public func replaceProfile(oldID: UUID?, newID: UUID, password: String) throws {
    try savePassword(password, for: newID)
    if let oldID, oldID != newID {
      try? deletePassword(for: oldID)
    }
  }
}
