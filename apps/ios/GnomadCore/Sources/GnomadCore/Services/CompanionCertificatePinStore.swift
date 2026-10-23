import Foundation

/// Stores server certificate fingerprints in Keychain, scoped to a saved host.
/// This persistence alone does not enforce pinning in the native FreeRDP engine.
public final class CompanionCertificatePinStore {
  public static let service = "systems.paperweight.gnomad.rdp-pins"
  private let access: KeychainAccessing

  public init(access: KeychainAccessing) { self.access = access }

  public func saveFingerprint(_ fingerprint: String, for profileID: UUID) throws {
    try access.save(account: profileID.uuidString, service: Self.service, data: Data(fingerprint.utf8))
  }

  public func readFingerprint(for profileID: UUID) throws -> String? {
    guard let data = try access.read(account: profileID.uuidString, service: Self.service) else { return nil }
    return String(data: data, encoding: .utf8)
  }

  public func deleteFingerprint(for profileID: UUID) throws {
    try access.delete(account: profileID.uuidString, service: Self.service)
  }
}
