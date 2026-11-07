import Foundation

/// How Not-Desk gives a Linux host's desktop a portrait shape for the phone.
/// Stored per host; read it as `notDeskMethod ?? .defaultMethod`.
public enum NotDeskMethod: String, CaseIterable, Codable, Sendable, Identifiable {
  /// GNOME Remote Desktop adds a separate virtual display for the phone
  /// (`/v1/display/mode` `phone`). The PC monitor is untouched.
  case extend
  /// The PC's single primary monitor is rotated to portrait for the session
  /// and put back afterwards (`/v1/display/mode` `rotate`). Only offered when
  /// the host reports `displayRotate == "supported"`.
  case rotatePrimary

  public static let defaultMethod: NotDeskMethod = .extend

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .extend: "Extend · own display"
    case .rotatePrimary: "Rotate · this monitor"
    }
  }

  public var explanation: String {
    switch self {
    case .extend:
      "Adds a separate display for this iPhone. Your PC's monitor stays as it is."
    case .rotatePrimary:
      "Turns your PC's main monitor to portrait while connected and puts it back when you disconnect. The person at the desk will see the screen rotate."
    }
  }
}
