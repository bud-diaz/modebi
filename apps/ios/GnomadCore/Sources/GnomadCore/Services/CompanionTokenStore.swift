import Foundation

public enum CompanionTokenStoreError: Error, Equatable {
  case missingToken
}

/// Stores the companion bearer token issued by `gnomadd` pairing in
/// Keychain, under a service distinct from `KeychainCredentialStore`'s RDP
/// password so the two credentials rotate independently.
public final class CompanionTokenStore {
  public static let service = "systems.paperweight.gnomad.companion"

  private let access: KeychainAccessing

  public init(access: KeychainAccessing) {
    self.access = access
  }

  public func saveToken(_ token: String, for profileID: UUID) throws {
    try access.save(
      account: profileID.uuidString,
      service: Self.service,
      data: Data(token.utf8)
    )
  }

  public func readToken(for profileID: UUID) throws -> String {
    guard let data = try access.read(account: profileID.uuidString, service: Self.service),
          let token = String(data: data, encoding: .utf8)
    else {
      throw CompanionTokenStoreError.missingToken
    }
    return token
  }

  public func deleteToken(for profileID: UUID) throws {
    try access.delete(account: profileID.uuidString, service: Self.service)
  }
}
