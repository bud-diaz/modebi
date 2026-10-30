import Foundation
import Testing
@testable import GnomadCore

struct OnDesktopQuickTileOrderStoreTests {
  private func makeDefaults() -> UserDefaults {
    let suiteName = "gnomad.test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return defaults
  }

  @Test func emptyStoreLoadsDefaultOrder() {
    #expect(OnDesktopQuickTileOrderStore.load(defaults: makeDefaults()) == OnDesktopQuickTileOrderStore.defaultOrder)
  }

  @Test func saveRoundTrips() {
    let defaults = makeDefaults()
    let custom: [OnDesktopQuickTileRole] = [.addShortcut, .terminal, .files]
    OnDesktopQuickTileOrderStore.save(custom, defaults: defaults)
    #expect(OnDesktopQuickTileOrderStore.load(defaults: defaults) == custom)
  }

  @Test func corruptPayloadReadsAsDefaultOrder() {
    let defaults = makeDefaults()
    defaults.set(Data("not json".utf8), forKey: OnDesktopQuickTileOrderStore.defaultsKey)
    #expect(OnDesktopQuickTileOrderStore.load(defaults: defaults) == OnDesktopQuickTileOrderStore.defaultOrder)
  }

  @Test func payloadMissingARoleReadsAsDefaultOrder() {
    let defaults = makeDefaults()
    OnDesktopQuickTileOrderStore.save([.terminal, .files], defaults: defaults)
    #expect(OnDesktopQuickTileOrderStore.load(defaults: defaults) == OnDesktopQuickTileOrderStore.defaultOrder)
  }

  @Test func saveIgnoresAPayloadMissingARole() {
    let defaults = makeDefaults()
    OnDesktopQuickTileOrderStore.save([.addShortcut, .terminal, .files], defaults: defaults)
    OnDesktopQuickTileOrderStore.save([.terminal, .files], defaults: defaults)
    #expect(OnDesktopQuickTileOrderStore.load(defaults: defaults) == [.addShortcut, .terminal, .files])
  }
}
