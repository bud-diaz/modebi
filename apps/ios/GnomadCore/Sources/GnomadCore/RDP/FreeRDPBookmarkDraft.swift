import Foundation

/// Transport-neutral description of the first iFreeRDP session Gnomad wants to launch.
///
/// This deliberately stays independent of FreeRDP/iFreeRDP Objective-C types so the
/// SwiftUI shell can compile and be tested before a pinned engine checkout is linked.
public struct FreeRDPBookmarkDraft: Equatable, Sendable {
  public enum CertificatePolicy: Equatable, Sendable {
    /// Let the embedded iFreeRDP UI or future Gnomad trust prompt handle an unknown server certificate.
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
  /// The mode the native bridge should start the session in. Can still change live
  /// afterward via `RDPClient.setInputMode(_:)`.
  public var inputMode: RDPInputMode
  /// See `RDPConnectionProfile.isTrustedViaPairing`.
  public var isTrustedViaPairing: Bool
  /// See `RDPConnectionProfile.allowNonLocalHost`.
  public var allowNonLocalHost: Bool

  public init(
    profile: RDPConnectionProfile,
    password: String,
    certificatePolicy: CertificatePolicy = .prompt,
    inputMode: RDPInputMode = .directTouch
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
    self.inputMode = inputMode
    self.isTrustedViaPairing = profile.isTrustedViaPairing
    self.allowNonLocalHost = profile.allowNonLocalHost
  }

  public var endpoint: String {
    port == 3389 ? host : "\(host):\(port)"
  }

  public var isLocalNetworkOnly: Bool {
    let target = host.lowercased()
    if target.hasSuffix(".local"), target.count > ".local".count { return true }
    if target.hasSuffix(".ts.net"), target.count > ".ts.net".count { return true }

    // Parse all four octets; string prefixes accept invalid and deceptive hostnames.
    let parts = target.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return false }
    let octets = parts.compactMap { part -> UInt8? in
      guard !part.isEmpty, part.allSatisfy({ $0 >= "0" && $0 <= "9" }) else { return nil }
      return UInt8(part)
    }
    guard octets.count == 4 else { return false }
    return octets[0] == 10 ||
      (octets[0] == 172 && (16...31).contains(octets[1])) ||
      (octets[0] == 192 && octets[1] == 168) ||
      (octets[0] == 100 && (64...127).contains(octets[1]))
  }
}
