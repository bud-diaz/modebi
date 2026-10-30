import Foundation

/// A user-authored "launch GNOMAD Terminal, then run this command"
/// shortcut -- the client-only equivalent of a macOS `.command` file.
/// Always targets GNOMAD's own built-in terminal, never an arbitrary
/// desktop app; global across every saved machine, since this is a
/// client-side habit, not a fact about any one host.
public struct CustomTerminalShortcut: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var name: String
  public var command: String

  public init(id: UUID = UUID(), name: String, command: String) {
    self.id = id
    self.name = name
    self.command = command
  }
}
