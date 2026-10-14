import Foundation
import Testing
@testable import ModebiCore

struct HostProfileStoreTests {
  private func makeDefaults() -> UserDefaults {
    let suiteName = "modebi.test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return defaults
  }

  private func makeProfile(host: String = "ubuntu.local", rdpPort: Int = 3389) -> HostProfile {
    HostProfile(
      displayName: "Ubuntu",
      host: host,
      rdpPort: rdpPort,
      username: "bud",
      security: .nla
    )
  }

  @Test func loadingEmptyStoreReturnsNil() throws {
    let store = HostProfileStore(defaults: makeDefaults())
    #expect(try store.load() == nil)
  }

  @Test func saveThenLoadReturnsTheSameProfile() throws {
    let defaults = makeDefaults()
    let store = HostProfileStore(defaults: defaults)
    let profile = makeProfile()

    try store.save(profile)

    #expect(try store.load() == profile)
  }

  @Test func loadAfterRelaunchSeesPersistedProfile() throws {
    let defaults = makeDefaults()
    let profile = makeProfile()
    try HostProfileStore(defaults: defaults).save(profile)

    let relaunchedStore = HostProfileStore(defaults: defaults)

    #expect(try relaunchedStore.load() == profile)
  }

  @Test func savingANewProfileReplacesTheOnlyHost() throws {
    let defaults = makeDefaults()
    let store = HostProfileStore(defaults: defaults)
    try store.save(makeProfile(host: "first.local"))

    try store.save(makeProfile(host: "second.local"))

    #expect(try store.load()?.host == "second.local")
  }

  @Test func loadingCorruptDataThrows() throws {
    let defaults = makeDefaults()
    defaults.set(Data("not json".utf8), forKey: HostProfileStore.defaultsKey)
    let store = HostProfileStore(defaults: defaults)

    #expect(throws: HostProfileStoreError.corruptData) {
      try store.load()
    }
  }

  @Test func savingAnInvalidPortThrowsAndDoesNotPersist() throws {
    let defaults = makeDefaults()
    let store = HostProfileStore(defaults: defaults)

    #expect(throws: HostProfileStoreError.invalidPort(0)) {
      try store.save(self.makeProfile(rdpPort: 0))
    }
    #expect(throws: HostProfileStoreError.invalidPort(70000)) {
      try store.save(self.makeProfile(rdpPort: 70_000))
    }
    #expect(try store.load() == nil)
  }

  @Test func savingABlankHostThrows() throws {
    let store = HostProfileStore(defaults: makeDefaults())

    #expect(throws: HostProfileStoreError.invalidHost) {
      try store.save(self.makeProfile(host: "   "))
    }
  }
}
