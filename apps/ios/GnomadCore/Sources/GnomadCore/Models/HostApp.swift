import Foundation

/// Mirrors `DesktopApp` from `host/gnomadd/src/apps.rs`'s `/v1/apps`
/// response (camelCase field names match the Rust `serde(rename_all =
/// "camelCase")` wire format) so Task 4.3 can decode it directly once the
/// bridge client exists. Not wired to a live companion yet.
public struct HostApp: Codable, Equatable, Identifiable, Sendable {
  public var id: String
  public var name: String
  public var genericName: String?
  public var icon: String?
  public var categories: [String]
  public var launchable: Bool

  public init(
    id: String,
    name: String,
    genericName: String? = nil,
    icon: String? = nil,
    categories: [String] = [],
    launchable: Bool = true
  ) {
    self.id = id
    self.name = name
    self.genericName = genericName
    self.icon = icon
    self.categories = categories
    self.launchable = launchable
  }
}
