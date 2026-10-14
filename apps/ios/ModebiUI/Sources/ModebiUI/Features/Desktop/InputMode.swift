import Foundation

public enum InputMode: String, CaseIterable, Identifiable, Sendable {
  case directTouch
  case trackpad

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .directTouch: "Direct"
    case .trackpad: "Trackpad"
    }
  }

  public var systemImage: String {
    switch self {
    case .directTouch: "hand.tap"
    case .trackpad: "rectangle.and.hand.point.up.left"
    }
  }
}
