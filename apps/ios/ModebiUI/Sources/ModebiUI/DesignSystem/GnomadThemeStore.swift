import Foundation
import Observation

/// Owns the active theme, persists the user's choice, and resolves the
/// correct default for a launch that has never saved one
/// (docs/Multi-Theme-System.md Phase 7). `GnomadPalette`'s static token
/// properties read `GnomadThemeStore.shared.current` directly -- Swift's
/// Observation runtime tracks that access through any call depth, so every
/// `View.body` that renders a `GnomadPalette` token re-renders on theme
/// change with no `@Environment` plumbing required at each of the ~20
/// existing call-site files. `.shared` is also injected into the
/// environment at the app root so new UI (the Appearance picker) can read
/// and mutate it the idiomatic way.
/// Not `@MainActor`: `GnomadPalette`'s computed properties (read from
/// dozens of call sites across the app, some of them free-standing
/// `private var`/`func` helpers with no actor annotation of their own) read
/// `current` synchronously and unconditionally. Making this type actor-isolated
/// would force every one of those call sites to become `@MainActor` too.
/// In practice this store is only ever mutated from a SwiftUI button action
/// and read from `View.body` -- both always on the main thread already --
/// so `shared` is deliberately opted out of Swift 6's global-variable
/// concurrency-safety check with `nonisolated(unsafe)` rather than pulling
/// actor isolation through the entire call graph.
@Observable
public final class GnomadThemeStore {
  nonisolated(unsafe) public static let shared = GnomadThemeStore()

  public private(set) var selectedID: GnomadThemeID
  public private(set) var current: GnomadTheme

  @ObservationIgnored private let defaults: UserDefaults

  static let themeDefaultsKey = "modebi.selectedThemeID"

  /// `defaults` is injectable for test isolation (same pattern as
  /// `GnomadPrivacyController`); the live app always uses `.shared`, which
  /// is backed by `UserDefaults.standard`.
  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    let resolvedID: GnomadThemeID
    if let raw = defaults.string(forKey: Self.themeDefaultsKey), let saved = GnomadThemeID(rawValue: raw) {
      resolvedID = saved
    } else {
      resolvedID = Self.defaultThemeIDForFreshLaunch(defaults: defaults)
    }
    self.selectedID = resolvedID
    self.current = GnomadTheme.theme(for: resolvedID)
  }

  /// Applies immediately and persists. A no-op if `id` is already active,
  /// so repeatedly tapping the current theme's row never writes to disk or
  /// triggers a redundant view update.
  public func select(_ id: GnomadThemeID) {
    guard id != selectedID else { return }
    selectedID = id
    current = GnomadTheme.theme(for: id)
    defaults.set(id.rawValue, forKey: Self.themeDefaultsKey)
  }

  /// New installs (no legacy GNOMAD state of any kind on disk) default to
  /// Field Notes. Installs upgrading from before the theme system existed
  /// default to Ubuntu Classic instead, so an existing user's appearance
  /// doesn't change out from under them the first time they open the
  /// updated app (Phase 7's explicit requirement).
  ///
  /// "Existing install" is detected via the presence of any preference key
  /// a pre-theme-system build could only have written by actually being
  /// used -- never a fragile version-number or first-launch flag, since
  /// none exists in this codebase to rely on (Phase 7: "do not invent
  /// unreliable installation-history detection"). Any one of these keys
  /// existing proves a prior build ran and did real work:
  /// - `systems.paperweight.modebi.hostProfiles.v2` -- `HostProfileStore`,
  ///   written the moment a user adds their first machine.
  /// - `gnomad.sessionHistory.v1` -- `SessionHistoryStore`, written after
  ///   the first completed/attempted RDP session.
  /// - `modebi.inputMode` -- `ModebiAppState`, written if the user ever
  ///   changed the Viewer input mode away from its built-in default.
  /// - `gnomad.requireDeviceAuthentication` -- `GnomadPrivacyController`,
  ///   written if the user ever toggled App Lock.
  ///
  /// A brand-new install matches none of these (there's nothing yet to
  /// have written them), so it correctly falls through to Field Notes.
  static func defaultThemeIDForFreshLaunch(defaults: UserDefaults) -> GnomadThemeID {
    let legacyKeys = [
      "systems.paperweight.modebi.hostProfiles.v2",
      "gnomad.sessionHistory.v1",
      "modebi.inputMode",
      "gnomad.requireDeviceAuthentication",
    ]
    let hasExistingInstallation = legacyKeys.contains { defaults.object(forKey: $0) != nil }
    return hasExistingInstallation ? .ubuntuClassic : .fieldNotes
  }
}
