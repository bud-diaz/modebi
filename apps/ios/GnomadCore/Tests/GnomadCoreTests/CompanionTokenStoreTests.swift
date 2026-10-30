import Foundation
import Testing
@testable import GnomadCore

struct CompanionTokenStoreTests {
  @Test func readingBeforePairingThrowsMissingToken() {
    let store = CompanionTokenStore(access: FakeKeychainAccess())

    #expect(throws: CompanionTokenStoreError.missingToken) {
      try store.readToken(for: UUID())
    }
  }

  @Test func savedTokenCanBeReadBack() throws {
    let store = CompanionTokenStore(access: FakeKeychainAccess())
    let profileID = UUID()

    try store.saveToken("companion-token", for: profileID)

    #expect(try store.readToken(for: profileID) == "companion-token")
  }

  @Test func reParingTheSameProfileReplacesTheToken() throws {
    let store = CompanionTokenStore(access: FakeKeychainAccess())
    let profileID = UUID()

    try store.saveToken("first-token", for: profileID)
    try store.saveToken("second-token", for: profileID)

    #expect(try store.readToken(for: profileID) == "second-token")
  }

  @Test func deletingRemovesTheToken() throws {
    let store = CompanionTokenStore(access: FakeKeychainAccess())
    let profileID = UUID()
    try store.saveToken("companion-token", for: profileID)

    try store.deleteToken(for: profileID)

    #expect(throws: CompanionTokenStoreError.missingToken) {
      try store.readToken(for: profileID)
    }
  }

  @Test func rdpPasswordAndCompanionTokenForTheSameProfileDoNotCollide() throws {
    let access = FakeKeychainAccess()
    let credentialStore = KeychainCredentialStore(access: access)
    let tokenStore = CompanionTokenStore(access: access)
    let profileID = UUID()

    try credentialStore.savePassword("rdp-secret", for: profileID)
    try tokenStore.saveToken("companion-token", for: profileID)

    #expect(try credentialStore.readPassword(for: profileID) == "rdp-secret")
    #expect(try tokenStore.readToken(for: profileID) == "companion-token")
  }
}
