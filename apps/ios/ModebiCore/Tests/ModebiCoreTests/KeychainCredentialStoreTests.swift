import Foundation
import Testing
@testable import ModebiCore

final class FakeKeychainAccess: KeychainAccessing {
  enum SimulatedFailure: Error, Equatable {
    case inaccessible
  }

  private var storage: [String: Data] = [:]
  var failNextCallWith: SimulatedFailure?

  private func key(account: String, service: String) -> String { "\(service)|\(account)" }

  func save(account: String, service: String, data: Data) throws {
    if let failure = failNextCallWith {
      failNextCallWith = nil
      throw failure
    }
    storage[key(account: account, service: service)] = data
  }

  func read(account: String, service: String) throws -> Data? {
    if let failure = failNextCallWith {
      failNextCallWith = nil
      throw failure
    }
    return storage[key(account: account, service: service)]
  }

  func delete(account: String, service: String) throws {
    if let failure = failNextCallWith {
      failNextCallWith = nil
      throw failure
    }
    storage.removeValue(forKey: key(account: account, service: service))
  }
}

struct KeychainCredentialStoreTests {
  @Test func readingBeforeAnySaveThrowsMissingCredential() {
    let store = KeychainCredentialStore(access: FakeKeychainAccess())

    #expect(throws: KeychainCredentialStoreError.missingCredential) {
      try store.readPassword(for: UUID())
    }
  }

  @Test func savedPasswordCanBeReadBack() throws {
    let store = KeychainCredentialStore(access: FakeKeychainAccess())
    let profileID = UUID()

    try store.savePassword("secret", for: profileID)

    #expect(try store.readPassword(for: profileID) == "secret")
  }

  @Test func savingAgainForTheSameProfileReplacesThePassword() throws {
    let store = KeychainCredentialStore(access: FakeKeychainAccess())
    let profileID = UUID()

    try store.savePassword("first", for: profileID)
    try store.savePassword("second", for: profileID)

    #expect(try store.readPassword(for: profileID) == "second")
  }

  @Test func deletingRemovesTheCredential() throws {
    let store = KeychainCredentialStore(access: FakeKeychainAccess())
    let profileID = UUID()
    try store.savePassword("secret", for: profileID)

    try store.deletePassword(for: profileID)

    #expect(throws: KeychainCredentialStoreError.missingCredential) {
      try store.readPassword(for: profileID)
    }
  }

  @Test func replacingTheProfileIdentityDeletesTheOldCredential() throws {
    let access = FakeKeychainAccess()
    let store = KeychainCredentialStore(access: access)
    let oldID = UUID()
    let newID = UUID()
    try store.savePassword("secret", for: oldID)

    try store.replaceProfile(oldID: oldID, newID: newID, password: "secret")

    #expect(try store.readPassword(for: newID) == "secret")
    #expect(throws: KeychainCredentialStoreError.missingCredential) {
      try store.readPassword(for: oldID)
    }
  }

  @Test func inaccessibleKeychainPropagatesAsAFailureDistinctFromMissing() {
    let access = FakeKeychainAccess()
    access.failNextCallWith = .inaccessible
    let store = KeychainCredentialStore(access: access)

    #expect(throws: FakeKeychainAccess.SimulatedFailure.inaccessible) {
      try store.readPassword(for: UUID())
    }
  }
}
