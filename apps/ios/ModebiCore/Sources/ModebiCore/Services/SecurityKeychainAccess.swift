#if canImport(Security)
import Foundation
import Security

public enum SecurityKeychainAccessError: Error, Equatable {
  /// Covers any OSStatus other than success/duplicate/not-found, e.g. the
  /// device being locked (errSecInteractionNotAllowed) after background.
  case osStatus(OSStatus)
}

/// Real Keychain-backed `KeychainAccessing`. Requires the item to be
/// readable only on this device, only while unlocked.
public struct SecurityKeychainAccess: KeychainAccessing {
  public init() {}

  private func baseQuery(account: String, service: String) -> [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: account,
    ]
  }

  public func save(account: String, service: String, data: Data) throws {
    let query = baseQuery(account: account, service: service)
    var attributesToSet: [CFString: Any] = [kSecValueData: data]

    let updateStatus = SecItemUpdate(query as CFDictionary, attributesToSet as CFDictionary)
    if updateStatus == errSecSuccess { return }
    guard updateStatus == errSecItemNotFound else {
      throw SecurityKeychainAccessError.osStatus(updateStatus)
    }

    attributesToSet.merge(query) { current, _ in current }
    attributesToSet[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    let addStatus = SecItemAdd(attributesToSet as CFDictionary, nil)
    guard addStatus == errSecSuccess else {
      throw SecurityKeychainAccessError.osStatus(addStatus)
    }
  }

  public func read(account: String, service: String) throws -> Data? {
    var query = baseQuery(account: account, service: service)
    query[kSecReturnData] = true
    query[kSecMatchLimit] = kSecMatchLimitOne

    var result: AnyObject?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess else {
      throw SecurityKeychainAccessError.osStatus(status)
    }
    return result as? Data
  }

  public func delete(account: String, service: String) throws {
    let query = baseQuery(account: account, service: service)
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw SecurityKeychainAccessError.osStatus(status)
    }
  }
}
#endif
