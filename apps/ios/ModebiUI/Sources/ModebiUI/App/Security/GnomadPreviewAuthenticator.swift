/// Preview-only fixture: never invokes LocalAuthentication or uses a real address.
@MainActor public final class GnomadPreviewAuthenticator: GnomadAuthenticating {
  public var available = true
  public var biometry: GnomadBiometry = .faceID
  public var shouldSucceed: Bool

  public init(shouldSucceed: Bool = false) { self.shouldSucceed = shouldSucceed }
  public func authenticate(reason: GnomadAuthenticationReason) async -> Bool { shouldSucceed }
}
