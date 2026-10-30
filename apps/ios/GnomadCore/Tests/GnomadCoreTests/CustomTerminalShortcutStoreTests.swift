import Foundation
import Testing
@testable import GnomadCore

struct CustomTerminalShortcutStoreTests {
  private func makeDefaults() -> UserDefaults {
    let suiteName = "gnomad.test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return defaults
  }

  @Test func emptyStoreLoadsNoShortcuts() {
    #expect(CustomTerminalShortcutStore(defaults: makeDefaults()).load().isEmpty)
  }

  @Test func saveAppendsNewShortcuts() {
    let store = CustomTerminalShortcutStore(defaults: makeDefaults())
    let first = CustomTerminalShortcut(name: "Claude", command: "claude")
    let second = CustomTerminalShortcut(name: "Top", command: "top")
    store.save(first)
    store.save(second)
    #expect(store.load().map(\.id) == [first.id, second.id])
  }

  @Test func savingTheSameIDUpdatesInPlace() {
    let store = CustomTerminalShortcutStore(defaults: makeDefaults())
    var shortcut = CustomTerminalShortcut(name: "Claude", command: "claude")
    store.save(shortcut)
    shortcut.command = "claude --resume"
    store.save(shortcut)
    let loaded = store.load()
    #expect(loaded.count == 1)
    #expect(loaded[0].command == "claude --resume")
  }

  @Test func deleteRemovesOnlyThatShortcut() {
    let store = CustomTerminalShortcutStore(defaults: makeDefaults())
    let kept = CustomTerminalShortcut(name: "Claude", command: "claude")
    let removed = CustomTerminalShortcut(name: "Top", command: "top")
    store.save(kept)
    store.save(removed)
    store.delete(removed.id)
    #expect(store.load().map(\.id) == [kept.id])
  }

  @Test func corruptPayloadReadsAsEmpty() {
    let defaults = makeDefaults()
    defaults.set(Data("not json".utf8), forKey: CustomTerminalShortcutStore.defaultsKey)
    #expect(CustomTerminalShortcutStore(defaults: defaults).load().isEmpty)
  }
}
