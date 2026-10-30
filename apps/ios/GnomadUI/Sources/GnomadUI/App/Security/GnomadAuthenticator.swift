import Foundation
import LocalAuthentication

public enum GnomadAuthenticationReason: Sendable {
  case appUnlock, endpointReveal, machineDetails, securitySetting

  public var prompt: String {
    switch self {
    case .appUnlock: "Unlock GNOMAD."
    case .endpointReveal: "View this machine’s network address."
    case .machineDetails: "View or edit this machine’s connection details."
    case .securitySetting: "Change GNOMAD’s app-lock setting."
    }
  }
}

public enum GnomadBiometry: Sendable {
  case faceID, touchID, device

  public var settingTitle: String {
    switch self {
    case .faceID: "Require Face ID to open GNOMAD"
    case .touchID: "Require Touch ID to open GNOMAD"
    case .device: "Require device authentication"
    }
  }

  public var unlockTitle: String {
    switch self {
    case .faceID: "Unlock with Face ID"
    case .touchID: "Unlock with Touch ID"
    case .device: "Unlock with device authentication"
    }
  }
}

@MainActor public protocol GnomadAuthenticating: AnyObject {
  var available: Bool { get }
  var biometry: GnomadBiometry { get }
  func authenticate(reason: GnomadAuthenticationReason) async -> Bool
}

/// One fresh context per attempt; deviceOwnerAuthentication includes system passcode recovery.
@MainActor public final class GnomadLocalAuthenticator: GnomadAuthenticating {
  public init() {}

  public var available: Bool {
    var error: NSError?
    return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
  }

  public var biometry: GnomadBiometry {
    let context = LAContext()
    var error: NSError?
    _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    switch context.biometryType {
    case .faceID: return .faceID
    case .touchID: return .touchID
    default: return .device
    }
  }

  public func authenticate(reason: GnomadAuthenticationReason) async -> Bool {
    let context = LAContext()
    var error: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
    do {
      return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason.prompt)
    } catch {
      return false
    }
  }
}
