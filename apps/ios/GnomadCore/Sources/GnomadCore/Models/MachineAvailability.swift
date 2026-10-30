import Foundation

/// Truthful machine reachability for a saved (not necessarily active)
/// `HostProfile`, distinct from the live, per-session `RDPConnectionState`
/// (docs/redesign_concept.md: "Distinguish Available, Connecting, Offline,
/// and Unknown. Do not present an unverified host as available.").
public enum MachineAvailability: Equatable, Sendable {
  case available
  case connecting
  case offline
  case unknown
}
