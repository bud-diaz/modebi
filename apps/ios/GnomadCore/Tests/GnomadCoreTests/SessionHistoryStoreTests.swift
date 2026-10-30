import Foundation
import Testing
@testable import GnomadCore

struct SessionHistoryStoreTests {
  private func makeDefaults() -> UserDefaults {
    let suiteName = "gnomad.test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return defaults
  }

  private func makeEntry(profileID: UUID = UUID(), outcome: SessionHistoryEntry.Outcome = .connected) -> SessionHistoryEntry {
    SessionHistoryEntry(profileID: profileID, machineLabel: "PAL", startedAt: Date(timeIntervalSince1970: 1_000), outcome: outcome)
  }

  @Test func emptyStoreLoadsNoEntries() {
    #expect(SessionHistoryStore(defaults: makeDefaults()).load().isEmpty)
  }

  @Test func recordInsertsNewestFirst() {
    let store = SessionHistoryStore(defaults: makeDefaults())
    let first = makeEntry()
    let second = makeEntry(outcome: .failed)
    store.record(first)
    store.record(second)
    #expect(store.load().map(\.id) == [second.id, first.id])
  }

  @Test func recordingTheSameIDUpdatesInPlace() {
    let store = SessionHistoryStore(defaults: makeDefaults())
    var entry = makeEntry()
    store.record(entry)
    store.record(makeEntry())
    entry.endedAt = Date(timeIntervalSince1970: 1_090)
    store.record(entry)
    let loaded = store.load()
    #expect(loaded.count == 2)
    #expect(loaded[1].id == entry.id)
    #expect(loaded[1].duration == 90)
  }

  @Test func historyIsCappedAtCapacity() {
    let store = SessionHistoryStore(defaults: makeDefaults())
    for _ in 0..<(SessionHistoryStore.capacity + 5) {
      store.record(makeEntry())
    }
    #expect(store.load().count == SessionHistoryStore.capacity)
  }

  @Test func removingAProfileDropsOnlyItsEntries() {
    let store = SessionHistoryStore(defaults: makeDefaults())
    let kept = UUID()
    let removed = UUID()
    store.record(makeEntry(profileID: kept))
    store.record(makeEntry(profileID: removed))
    store.removeEntries(for: removed)
    #expect(store.load().map(\.profileID) == [kept])
  }

  @Test func corruptPayloadReadsAsEmpty() {
    let defaults = makeDefaults()
    defaults.set(Data("not json".utf8), forKey: SessionHistoryStore.defaultsKey)
    #expect(SessionHistoryStore(defaults: defaults).load().isEmpty)
  }

  @Test func durationIsOnlyReportedForEndedConnectedSessions() {
    var failed = makeEntry(outcome: .failed)
    failed.endedAt = Date(timeIntervalSince1970: 2_000)
    #expect(failed.duration == nil)
    #expect(makeEntry().duration == nil)
  }
}
