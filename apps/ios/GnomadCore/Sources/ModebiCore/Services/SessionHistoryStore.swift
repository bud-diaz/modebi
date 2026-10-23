import Foundation

/// One finished or failed connection attempt, for the Activity tab
/// (docs/gnomad-redesign-spec.md section 12.1: real local session history
/// only, no invented telemetry).
///
/// Deliberately stores the user's own machine *label*, never the hostname,
/// address, username or any error text that might echo one -- spec 15 keeps
/// endpoints out of anything that isn't strictly needed.
public struct SessionHistoryEntry: Codable, Equatable, Identifiable, Sendable {
  public enum Outcome: String, Codable, Sendable {
    /// A session connected; `endedAt` is set when it ended.
    case connected
    /// The attempt never reached a usable session.
    case failed
    /// The user cancelled before the session was ready.
    case cancelled
  }

  public var id: UUID
  public var profileID: UUID
  public var machineLabel: String
  public var startedAt: Date
  public var endedAt: Date?
  public var outcome: Outcome

  public init(
    id: UUID = UUID(),
    profileID: UUID,
    machineLabel: String,
    startedAt: Date,
    endedAt: Date? = nil,
    outcome: Outcome
  ) {
    self.id = id
    self.profileID = profileID
    self.machineLabel = machineLabel
    self.startedAt = startedAt
    self.endedAt = endedAt
    self.outcome = outcome
  }

  public var duration: TimeInterval? {
    guard outcome == .connected, let endedAt else { return nil }
    return max(0, endedAt.timeIntervalSince(startedAt))
  }
}

/// Newest-first, capped session history in `UserDefaults`. A corrupt payload
/// reads as empty rather than throwing -- history is a convenience, and a
/// bad blob must never block the dashboard.
public final class SessionHistoryStore {
  public static let defaultsKey = "gnomad.sessionHistory.v1"
  public static let capacity = 100

  private struct StoredPayload: Codable {
    var version: Int
    var entries: [SessionHistoryEntry]
  }

  private let defaults: UserDefaults

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  public func load() -> [SessionHistoryEntry] {
    guard let data = defaults.data(forKey: Self.defaultsKey),
          let payload = try? JSONDecoder().decode(StoredPayload.self, from: data) else {
      return []
    }
    return payload.entries
  }

  /// Inserts `entry` at the front, or replaces an existing entry with the
  /// same id in place (used to stamp `endedAt` on a connected session).
  @discardableResult
  public func record(_ entry: SessionHistoryEntry) -> [SessionHistoryEntry] {
    var entries = load()
    if let index = entries.firstIndex(where: { $0.id == entry.id }) {
      entries[index] = entry
    } else {
      entries.insert(entry, at: 0)
    }
    if entries.count > Self.capacity {
      entries.removeLast(entries.count - Self.capacity)
    }
    save(entries)
    return entries
  }

  /// Drops every entry for a deleted machine so its label doesn't linger.
  @discardableResult
  public func removeEntries(for profileID: UUID) -> [SessionHistoryEntry] {
    let entries = load().filter { $0.profileID != profileID }
    save(entries)
    return entries
  }

  public func clear() {
    defaults.removeObject(forKey: Self.defaultsKey)
  }

  private func save(_ entries: [SessionHistoryEntry]) {
    guard let data = try? JSONEncoder().encode(StoredPayload(version: 1, entries: entries)) else { return }
    defaults.set(data, forKey: Self.defaultsKey)
  }
}
