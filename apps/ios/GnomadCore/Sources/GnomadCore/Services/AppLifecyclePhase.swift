import Foundation

/// Core-native mirror of SwiftUI's `ScenePhase`, so `ConnectionCoordinator` stays
/// testable without importing SwiftUI (which doesn't exist off-Apple-platforms).
/// The App target maps `ScenePhase` to this at the call site.
public enum AppLifecyclePhase: Equatable, Sendable {
  case active
  case inactive
  case background
}
