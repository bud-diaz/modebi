/// Maps `ConnectionFlow` to GNOMAD's connection-experience copy
/// (docs/gnomad-redesign-spec.md sections 8.2 and 13).
///
/// Honesty rule (spec 0.9, 8.2): every label here corresponds to a real
/// application state. `ConnectionFlow`'s doc comment lists which event backs
/// each step. Nothing in this file may introduce a stage the app can't
/// observe -- skip or combine instead.
enum ConnectionStageCopy {
  static func timelineLabel(for step: ConnectionFlow.Step, hostName: String, viaFallback: Bool = false) -> String {
    switch step {
    case .locate: "Locating machine..."
    case .found: viaFallback ? "\(hostName) found via Tailscale." : "\(hostName) found."
    case .adapt: "Adapting desktop..."
    case .negotiate: "Negotiating session..."
    case .ready: "You're not at your desk."
    }
  }

  /// One-line VoiceOver announcement for the current stage only (spec 8.3:
  /// don't re-read the entire timeline).
  static func announcement(for flow: ConnectionFlow) -> String {
    switch flow.stage {
    case .locating: "Locating \(flow.hostName)"
    case .adapting: "Adapting desktop for this screen"
    case .negotiating: "Negotiating session with \(flow.hostName)"
    case .reconnecting: "Reconnecting to \(flow.hostName)"
    case .failed(let reason, _): "Connection failed. \(reason)"
    }
  }

  /// Plain-language failure copy for a probe that positively failed.
  static func unreachable(hostName: String, port: Int) -> String {
    "Couldn't reach \(hostName) on port \(port). Check that it's awake and on this network, then try again."
  }

  /// Failure copy when both the primary and Tailscale addresses were tried
  /// and neither responded (spec honesty rule: say what was actually tried).
  static func unreachableBoth(hostName: String, port: Int) -> String {
    "Couldn't reach \(hostName) on the local network or its Tailscale address (port \(port)). Check that it's awake and reachable, then try again."
  }
}
