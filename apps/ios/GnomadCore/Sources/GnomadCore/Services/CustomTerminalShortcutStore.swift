import Foundation

/// User-defined terminal shortcuts, in `UserDefaults`. A corrupt payload
/// reads as empty rather than throwing -- same convention as
/// `SessionHistoryStore`, since shortcuts are a convenience that must never
/// block the dashboard.
public final class CustomTerminalShortcutStore {
  public static let defaultsKey = "gnomad.customTerminalShortcuts.v1"

  private struct StoredPayload: Codable {
    var version: Int
    var shortcuts: [CustomTerminalShortcut]
  }

  private let defaults: UserDefaults

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  public func load() -> [CustomTerminalShortcut] {
    guard let data = defaults.data(forKey: Self.defaultsKey),
          let payload = try? JSONDecoder().decode(StoredPayload.self, from: data) else {
      return []
    }
    return payload.shortcuts
  }

  /// Inserts `shortcut` at the end, or replaces an existing one with the
  /// same id in place (used when editing).
  @discardableResult
  public func save(_ shortcut: CustomTerminalShortcut) -> [CustomTerminalShortcut] {
    var shortcuts = load()
    if let index = shortcuts.firstIndex(where: { $0.id == shortcut.id }) {
      shortcuts[index] = shortcut
    } else {
      shortcuts.append(shortcut)
    }
    persist(shortcuts)
    return shortcuts
  }

  @discardableResult
  public func delete(_ id: UUID) -> [CustomTerminalShortcut] {
    let shortcuts = load().filter { $0.id != id }
    persist(shortcuts)
    return shortcuts
  }

  private func persist(_ shortcuts: [CustomTerminalShortcut]) {
    guard let data = try? JSONEncoder().encode(StoredPayload(version: 1, shortcuts: shortcuts)) else { return }
    defaults.set(data, forKey: Self.defaultsKey)
  }
}
