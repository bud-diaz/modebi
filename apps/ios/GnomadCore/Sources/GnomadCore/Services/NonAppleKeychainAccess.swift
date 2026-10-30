import Foundation

#if !canImport(Security)
/// Linux-test placeholder; production Apple targets use SecurityKeychainAccess.
public struct SecurityKeychainAccess: KeychainAccessing {
  public init() {}
  public func save(account: String, service: String, data: Data) throws { throw KeychainCredentialStoreError.missingCredential }
  public func read(account: String, service: String) throws -> Data? { nil }
  public func delete(account: String, service: String) throws {}
}
#endif
