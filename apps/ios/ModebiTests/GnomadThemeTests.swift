import Foundation
import Testing
@testable import ModebiUI

@Suite(.serialized) @MainActor struct GnomadThemeRegistryTests {
  @Test func allSixThemesExist() {
    #expect(GnomadTheme.all.count == 6)
  }

  @Test func themeIDsAreUnique() {
    let ids = GnomadTheme.all.map(\.id)
    #expect(Set(ids).count == ids.count)
  }

  @Test func fieldNotesIsRegisteredAndIsTheDefaultForFreshLaunches() {
    #expect(GnomadTheme.all.contains { $0.id == .fieldNotes })
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    #expect(GnomadThemeStore.defaultThemeIDForFreshLaunch(defaults: defaults) == .fieldNotes)
  }

  @Test func ubuntuClassicPreservesTheOriginalPalette() {
    let theme = GnomadTheme.ubuntuClassic
    #expect(theme.id == .ubuntuClassic)
    #expect(theme.background == Color(hex: 0x211A2E))
    #expect(theme.primary == Color(hex: 0xFF9A55))
    #expect(theme.secondary == Color(hex: 0xB6A3E3))
    #expect(theme.success == Color(hex: 0xA6DFA3))
    #expect(theme.error == Color(hex: 0xF08B96))
    #expect(theme.terminalBackground == Color(hex: 0x2C001E))
    #expect(theme.navigationBackground == Color(hex: 0x241B31))
  }

  @Test(arguments: GnomadTheme.all) func everyThemeResolvesByID(_ theme: GnomadTheme) {
    #expect(GnomadTheme.theme(for: theme.id).id == theme.id)
  }

  @Test(arguments: [
    (GnomadThemeID.fieldNotes, "Field Notes"),
    (.ubuntuClassic, "Ubuntu Classic"),
    (.evergreen, "Evergreen"),
    (.afterhours, "Afterhours"),
    (.ultraviolet, "Ultraviolet"),
    (.signal, "Signal"),
  ])
  func displayNamesMatchSpec(_ id: GnomadThemeID, _ expectedName: String) {
    #expect(GnomadTheme.theme(for: id).displayName == expectedName)
  }

  @Test func unknownThemeIDFallsBackSafely() {
    // `theme(for:)` can only ever be called with a real `GnomadThemeID`
    // case, so the "unknown ID" failure mode in practice is a *persisted*
    // raw string no longer matching any case -- exercised directly below
    // via `GnomadThemeStore`'s decode path instead of here.
    #expect(GnomadThemeID(rawValue: "not-a-real-theme") == nil)
  }
}

@Suite(.serialized) @MainActor struct GnomadThemeStorePersistenceTests {
  @Test func selectionPersistsAndRestoresOnNextLaunch() {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    let store = GnomadThemeStore(defaults: defaults)
    store.select(.evergreen)
    #expect(defaults.string(forKey: GnomadThemeStore.themeDefaultsKey) == "evergreen")

    let relaunched = GnomadThemeStore(defaults: defaults)
    #expect(relaunched.selectedID == .evergreen)
    #expect(relaunched.current.id == .evergreen)
  }

  @Test func invalidPersistedThemeIDFallsBackToFreshLaunchDefault() {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    defaults.set("not-a-real-theme", forKey: GnomadThemeStore.themeDefaultsKey)
    let store = GnomadThemeStore(defaults: defaults)
    #expect(store.selectedID == .fieldNotes)
  }

  @Test func missingPreferenceIsHandledGracefullyAsFreshInstall() {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    let store = GnomadThemeStore(defaults: defaults)
    #expect(store.selectedID == .fieldNotes)
  }

  @Test func existingInstallationMigratesToUbuntuClassic() {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    defaults.set(true, forKey: "gnomad.requireDeviceAuthentication")
    #expect(GnomadThemeStore.defaultThemeIDForFreshLaunch(defaults: defaults) == .ubuntuClassic)

    let store = GnomadThemeStore(defaults: defaults)
    #expect(store.selectedID == .ubuntuClassic)
  }

  @Test(arguments: [
    "systems.paperweight.modebi.hostProfiles.v2",
    "gnomad.sessionHistory.v1",
    "modebi.inputMode",
    "gnomad.requireDeviceAuthentication",
  ])
  func anyLegacyKeyAloneTriggersMigration(_ legacyKey: String) {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    defaults.set("marker", forKey: legacyKey)
    #expect(GnomadThemeStore.defaultThemeIDForFreshLaunch(defaults: defaults) == .ubuntuClassic)
  }

  @Test func selectingTheSameThemeTwiceDoesNotRewriteDefaults() {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    let store = GnomadThemeStore(defaults: defaults)
    store.select(.signal)
    defaults.removeObject(forKey: GnomadThemeStore.themeDefaultsKey)
    store.select(.signal) // already selected -- must be a no-op, no re-write
    #expect(defaults.string(forKey: GnomadThemeStore.themeDefaultsKey) == nil)
  }

  @Test func selectingDoesNotTouchUnrelatedPreferences() {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    defaults.set("directTouch", forKey: "modebi.inputMode")
    let store = GnomadThemeStore(defaults: defaults)
    store.select(.ultraviolet)
    #expect(defaults.string(forKey: "modebi.inputMode") == "directTouch")
  }
}

@Suite @MainActor struct GnomadPaletteThemeIntegrationTests {
  @Test func paletteTokensReflectTheActiveSharedTheme() {
    let originalID = GnomadThemeStore.shared.selectedID
    defer { GnomadThemeStore.shared.select(originalID) }

    GnomadThemeStore.shared.select(.signal)
    #expect(GnomadPalette.primary == Color(hex: 0xF5D76E))

    GnomadThemeStore.shared.select(.ubuntuClassic)
    #expect(GnomadPalette.primary == Color(hex: 0xFF9A55))
  }
}
