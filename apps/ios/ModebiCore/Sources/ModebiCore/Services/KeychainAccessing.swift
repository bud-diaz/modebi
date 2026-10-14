import Foundation

/// Seam over the platform Keychain so `KeychainCredentialStore`'s logic is
/// testable without Security.framework, which doesn't exist off-Apple-platforms.
public protocol KeychainAccessing {
  func save(account: String, service: String, data: Data) throws
  func read(account: String, service: String) throws -> Data?
  func delete(account: String, service: String) throws
}
