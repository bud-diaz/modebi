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

  @Test func loadingEmptyStoreReturnsAnEmptySnapshot() throws {
    let store = HostProfileStore(defaults: makeDefaults())
    let snapshot = try store.load()
    #expect(snapshot.profiles.isEmpty)
    #expect(snapshot.activeProfileID == nil)
  }

  @Test func saveThenLoadReturnsTheSameSnapshot() throws {
    let defaults = makeDefaults()
    let store = HostProfileStore(defaults: defaults)
    let profile = makeProfile()

    try store.save(.init(profiles: [profile], activeProfileID: profile.id))

    let snapshot = try store.load()
    #expect(snapshot.profiles == [profile])
    #expect(snapshot.activeProfileID == profile.id)
  }

  @Test func loadAfterRelaunchSeesPersistedProfiles() throws {
    let defaults = makeDefaults()
    let profile = makeProfile()
    try HostProfileStore(defaults: defaults).save(.init(profiles: [profile], activeProfileID: profile.id))

    let relaunchedStore = HostProfileStore(defaults: defaults)

    #expect(try relaunchedStore.load().profiles == [profile])
  }

  @Test func savingAdditionalProfilesKeepsEarlierOnesAroundUnchanged() throws {
    let defaults = makeDefaults()
    let store = HostProfileStore(defaults: defaults)
    let first = makeProfile(host: "first.local")
    let second = makeProfile(host: "second.local")
    try store.save(.init(profiles: [first], activeProfileID: first.id))

    try store.save(.init(profiles: [first, second], activeProfileID: second.id))

    let snapshot = try store.load()
    #expect(snapshot.profiles == [first, second])
    #expect(snapshot.activeProfileID == second.id)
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
      try store.save(.init(profiles: [self.makeProfile(rdpPort: 0)]))
    }
    #expect(throws: HostProfileStoreError.invalidPort(70_000)) {
      try store.save(.init(profiles: [self.makeProfile(rdpPort: 70_000)]))
    }
    #expect(try store.load().profiles.isEmpty)
  }

  @Test func savingABlankHostThrows() throws {
    let store = HostProfileStore(defaults: makeDefaults())

    #expect(throws: HostProfileStoreError.invalidHost) {
      try store.save(.init(profiles: [self.makeProfile(host: "   ")]))
    }
  }

  /// Profiles saved before `tailscaleHost` existed have no such key in their
  /// persisted JSON; decoding must treat it as absent rather than fail.
  @Test func loadingAProfileSavedBeforeTailscaleHostExistedDefaultsItToNil() throws {
    let defaults = makeDefaults()
    let id = UUID()
    let json = """
    {
      "version": 2,
      "profiles": [{
        "id": "\(id.uuidString)",
        "displayName": "Ubuntu",
        "host": "ubuntu.local",
        "rdpPort": 3389,
        "username": "bud",
        "security": 3
      }],
      "activeProfileID": "\(id.uuidString)"
    }
    """
    defaults.set(Data(json.utf8), forKey: HostProfileStore.defaultsKey)
    let store = HostProfileStore(defaults: defaults)

    let snapshot = try store.load()

    #expect(snapshot.profiles.count == 1)
    #expect(snapshot.profiles.first?.tailscaleHost == nil)
  }
}
