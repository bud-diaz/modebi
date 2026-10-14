import Foundation

/// Transport-neutral description of the first iFreeRDP session Modebi wants to launch.
///
/// This deliberately stays independent of FreeRDP/iFreeRDP Objective-C types so the
/// SwiftUI shell can compile and be tested before a pinned engine checkout is linked.
public struct FreeRDPBookmarkDraft: Equatable, Sendable {
  public enum CertificatePolicy: Equatable, Sendable {
    /// Let the embedded iFreeRDP UI or future Modebi trust prompt handle an unknown server certificate.
    case prompt

    /// Require the server certificate hash captured during a prior trusted enrollment.
    case pinnedSHA256(String)

    /// Spike-only escape hatch for LAN lab testing. Production UI should not default to this.
    case allowUnverifiedForLocalSpikeOnly
  }

  public var host: String
  public var port: Int
  public var username: String
  public var password: String
  public var displayName: String
  public var width: Int
  public var height: Int
  public var security: RDPConnectionSecurity
  public var certificatePolicy: CertificatePolicy

  public init(
    profile: RDPConnectionProfile,
    password: String,
    certificatePolicy: CertificatePolicy = .prompt
  ) {
    self.host = profile.host
    self.port = profile.port
    self.username = profile.username
    self.password = password
    self.displayName = profile.displayName
    self.width = profile.preferredWidth
    self.height = profile.preferredHeight
    self.security = profile.security
    self.certificatePolicy = certificatePolicy
  }

  public var endpoint: String {
    port == 3389 ? host : "\(host):\(port)"
  }

  public var isLocalNetworkOnly: Bool {
    host.hasSuffix(".local") ||
      host.hasPrefix("10.") ||
      host.hasPrefix("192.168.") ||
      host.range(of: #"^172\.(1[6-9]|2[0-9]|3[0-1])\."#, options: .regularExpression) != nil
  }
}
