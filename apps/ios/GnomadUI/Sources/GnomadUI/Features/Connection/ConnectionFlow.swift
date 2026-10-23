import Foundation

/// The pre-session connection experience (docs/gnomad-redesign-spec.md
/// section 8), driven only by real events -- see `GnomadAppState.beginConnection`.
///
/// Every stage maps to something the app actually does:
/// - `locating`: a real TCP probe of the saved endpoint (`HostReachabilityProbe`).
/// - `found`: that probe succeeded. Skipped (never faked) when the probe was
///   inconclusive and the app proceeds on the saved endpoint anyway.
/// - `adapting`: the companion is reconfiguring the remote display for this
///   phone (`CompanionCoordinator.prepareDisplay(phone: true)`). Only present
///   when phone display is on; otherwise the step is skipped.
/// - `negotiating`: the RDP transport/auth handshake is in flight. The native
///   session view covers SwiftUI from here, so it shows this stage itself.
/// - `ready`: the bridge reported the session connected; the flow ends and
///   the live desktop is on screen.
///
/// Adapting runs *before* negotiating because the host display must be
/// resized before RDP connects -- the timeline shows the real order rather
/// than the concept sheet's illustrative one.
public struct ConnectionFlow: Equatable, Sendable {
  public enum Stage: Equatable, Sendable {
    case locating
    case adapting
    case negotiating
    case reconnecting
    case failed(reason: String, canRetry: Bool)
  }

  public enum Step: CaseIterable, Sendable {
    case locate, found, adapt, negotiate, ready
  }

  public enum StepState: Equatable, Sendable {
    case pending, active, done, skipped
  }

  /// Which saved address this attempt actually reached -- set only once a
  /// reachability probe positively confirms one, so downstream copy never
  /// claims a fallback that didn't really happen (spec 0.9/8.2 honesty rule).
  public enum EndpointKind: Equatable, Sendable {
    case primary
    case tailscale
  }

  public var profileID: UUID
  public var hostName: String
  public var stage: Stage
  /// The probe positively confirmed the endpoint (`found` really happened).
  public var endpointConfirmed: Bool
  /// Set once a probe confirms which saved address this attempt is using.
  /// `nil` until `endpointConfirmed` (or the attempt proceeds unconfirmed).
  public var connectedVia: EndpointKind? = nil
  /// Phone display is on, so the adapt step is real for this attempt.
  public var adaptsDisplay: Bool
  /// Monotonic attempt id; late callbacks from a superseded or cancelled
  /// attempt compare against this and drop themselves.
  public var generation: Int

  public var isFailed: Bool {
    if case .failed = stage { return true }
    return false
  }

  public var isReconnecting: Bool { stage == .reconnecting }

  /// Visible timeline steps, in the order they actually run.
  public var steps: [Step] {
    adaptsDisplay ? [.locate, .found, .adapt, .negotiate, .ready] : [.locate, .found, .negotiate, .ready]
  }

  public func state(of step: Step) -> StepState {
    let current: Step
    switch stage {
    case .locating: current = .locate
    case .adapting: current = .adapt
    case .negotiating, .reconnecting, .failed: current = .negotiate
    }
    let order = steps
    guard let stepIndex = order.firstIndex(of: step), let currentIndex = order.firstIndex(of: current) else {
      return .pending
    }
    if step == .found && stepIndex < currentIndex && !endpointConfirmed { return .skipped }
    if stepIndex < currentIndex { return .done }
    if stepIndex == currentIndex { return isFailed ? .pending : .active }
    return .pending
  }

  /// User-facing host label: control characters removed, whitespace
  /// collapsed, length-limited (spec 13: "sanitized and length-limited").
  public static func sanitizedHostName(_ raw: String, limit: Int = 24) -> String {
    let cleaned = raw.unicodeScalars
      .map { CharacterSet.controlCharacters.contains($0) ? " " : String($0) }
      .joined()
      .split(whereSeparator: \.isWhitespace)
      .joined(separator: " ")
    guard !cleaned.isEmpty else { return "Machine" }
    guard cleaned.count > limit else { return cleaned }
    return String(cleaned.prefix(limit - 1)) + "…"
  }
}
