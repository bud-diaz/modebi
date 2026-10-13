import Foundation

enum InputMode: String, CaseIterable, Identifiable, Sendable {
  case directTouch
  case trackpad

  var id: String { rawValue }

  var title: String {
    switch self {
    case .directTouch: "Direct"
    case .trackpad: "Trackpad"
    }
  }

  var systemImage: String {
    switch self {
    case .directTouch: "hand.tap"
    case .trackpad: "rectangle.and.hand.point.up.left"
    }
  }
}
