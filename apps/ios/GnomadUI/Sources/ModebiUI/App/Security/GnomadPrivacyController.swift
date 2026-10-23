import Foundation
import Observation

/// Presentation-only: no saved address, even malformed, influences the mask length.
public struct GnomadEndpointPresentation {
  public let host: String
  public let port: Int
  public init(host: String, port: Int) { self.host = host; self.port = port }
  public var masked: String { "••••••••:\(port)" }
  public var revealed: String { "\(host):\(port)" }
  public func accessibilityValue(revealed isRevealed: Bool) -> String {
    isRevealed ? revealed : masked
  }
}

@Observable @MainActor public final class GnomadPrivacyController {
  public private(set) var appLockEnabled: Bool
  public private(set) var isLocked: Bool
  public private(set) var isSceneActive = false
  public private(set) var recoveryMessage: String?
  public let authenticator: any GnomadAuthenticating

  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let now: () -> Date
  @ObservationIgnored private var authorizationUntil: Date?
  private var revealedUntil: [UUID: Date] = [:]
  @ObservationIgnored private var authenticating = false
  @ObservationIgnored private var generation = 0
  private static let preferenceKey = "gnomad.requireDeviceAuthentication"

  public init(authenticator: (any GnomadAuthenticating)? = nil,
              defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
    self.authenticator = authenticator ?? GnomadLocalAuthenticator()
    self.defaults = defaults
    self.now = now
    let enabled = defaults.bool(forKey: Self.preferenceKey)
    appLockEnabled = enabled
    isLocked = enabled
  }

  public var isShieldVisible: Bool { !isSceneActive || isLocked }
  public var settingTitle: String { authenticator.biometry.settingTitle }

  public func isEndpointRevealed(_ id: UUID) -> Bool {
    isSceneActive && !isLocked && !isShieldVisible && (revealedUntil[id].map { $0 > now() } ?? false)
  }

  /// Call when Machines leaves the view hierarchy (including a tab switch).
  public func concealEndpoints() { revealedUntil.removeAll() }
  public func hideEndpoint(_ id: UUID) { revealedUntil.removeValue(forKey: id) }

  public func revealEndpoint(_ id: UUID) async -> Bool {
    guard await authorize(.endpointReveal), isSceneActive, !isLocked else { return false }
    let expiry = now().addingTimeInterval(15)
    revealedUntil[id] = expiry
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(15))
      guard let self, self.revealedUntil[id] == expiry else { return }
      self.hideEndpoint(id)
    }
    return true
  }

  /// Caller must only assign editingProfile AFTER this returns true.
  public func authorize(_ reason: GnomadAuthenticationReason) async -> Bool {
    guard isSceneActive, !isLocked else { return false }
    return await authenticate(reason, allowsGrace: true)
  }

  @discardableResult public func unlock() async -> Bool {
    guard isSceneActive, isLocked else { return !isLocked && isSceneActive }
    let success = await authenticate(.appUnlock, allowsGrace: false)
    if success { isLocked = false }
    return success
  }

  @discardableResult public func setAppLockEnabled(_ enabled: Bool) async -> Bool {
    guard enabled != appLockEnabled else { return true }
    guard isSceneActive, !isLocked else { return false }
    // Changing the setting ALWAYS prompts, even inside a previous grace period.
    guard await authenticate(.securitySetting, allowsGrace: false) else { return false }
    appLockEnabled = enabled
    defaults.set(enabled, forKey: Self.preferenceKey)
    if !enabled { isLocked = false }
    return true
  }

  public func sceneDidChange(isActive: Bool, isBackground: Bool) {
    isSceneActive = isActive
    if !isActive {
      concealEndpoints()
      if isBackground {
        authorizationUntil = nil
        generation += 1
        if appLockEnabled { isLocked = true }
      }
    }
  }

  public func lock() {
    isLocked = true
    authorizationUntil = nil
    concealEndpoints()
    generation += 1
  }

  private func authenticate(_ reason: GnomadAuthenticationReason, allowsGrace: Bool) async -> Bool {
    if allowsGrace, let authorizationUntil, authorizationUntil > now() { return true }
    guard !authenticating else { return false }
    guard authenticator.available else {
      recoveryMessage = "Set up a device passcode in iOS Settings to protect GNOMAD."
      return false
    }
    authenticating = true
    recoveryMessage = nil
    let attemptGeneration = generation
    defer { authenticating = false }
    let success = await authenticator.authenticate(reason: reason)
    guard success, attemptGeneration == generation else { return false }
    authorizationUntil = now().addingTimeInterval(60)
    return true
  }
}
