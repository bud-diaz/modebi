import Foundation

/// The three fixed roles shown in "On Desktop"'s collapsed state. Always
/// exactly these three -- host apps stay in the expanded grid -- only their
/// left-to-right order is user-customizable.
public enum OnDesktopQuickTileRole: String, Codable, CaseIterable, Identifiable, Sendable {
  case terminal
  case files
  case addShortcut

  public var id: String { rawValue }
}

/// Global, client-side tile order for "On Desktop"'s collapsed row. This is a
/// UI layout preference, not host-specific data, so it lives in `UserDefaults`
/// rather than on `HostProfile`/`HostProfileStore` -- the same order applies
/// across every saved machine. A corrupt or stale (missing/extra role)
/// payload reads as the default order rather than throwing.
public struct OnDesktopQuickTileOrderStore {
  public static let defaultsKey = "gnomad.onDesktopQuickTileOrder.v1"
  public static let defaultOrder: [OnDesktopQuickTileRole] = [.terminal, .files, .addShortcut]

  private struct StoredPayload: Codable {
    var version: Int
    var order: [OnDesktopQuickTileRole]
  }

  public static func load(defaults: UserDefaults = .standard) -> [OnDesktopQuickTileRole] {
    guard let data = defaults.data(forKey: defaultsKey),
          let payload = try? JSONDecoder().decode(StoredPayload.self, from: data),
          Set(payload.order) == Set(defaultOrder)
    else {
      return defaultOrder
    }
    return payload.order
  }

  public static func save(_ order: [OnDesktopQuickTileRole], defaults: UserDefaults = .standard) {
    guard Set(order) == Set(defaultOrder),
          let data = try? JSONEncoder().encode(StoredPayload(version: 1, order: order))
    else { return }
    defaults.set(data, forKey: defaultsKey)
  }
}
