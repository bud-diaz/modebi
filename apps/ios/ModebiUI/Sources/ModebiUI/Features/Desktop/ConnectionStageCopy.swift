import ModebiCore

/// Maps `RDPConnectionState` to GNOMAD's connection-experience copy.
///
/// docs/redesign_concept.md section 7 proposes five stages -- "LOCATING
/// MACHINE...", "PAL FOUND.", "NEGOTIATING SESSION...", "ADAPTING
/// DESKTOP...", "YOU'RE NOT AT YOUR DESK." -- but explicitly as *proposed*
/// copy, with the instruction to map each message to a real, observable
/// stage and skip stages that don't apply, not to fabricate progress.
///
/// `RDPConnectionState` only has one stage between idle and connected --
/// `.connecting`/`.reconnecting` -- with no intermediate handshake or
/// channel-negotiation signal anywhere in `ConnectionCoordinator` or the
/// FreeRDP bridge today. So the richer "PAL FOUND" / "NEGOTIATING SESSION"
/// / "ADAPTING DESKTOP" lines are intentionally not implemented: showing
/// them here would mean inventing progress the app can't actually observe,
/// which the spec itself forbids. Instrumenting the bridge with real
/// handshake/negotiation/framebuffer-ready callbacks is separate, future,
/// backend-adjacent work.
enum ConnectionStageCopy {
  static func title(for state: RDPConnectionState) -> String {
    switch state {
    case .disconnected: "Not connected"
    case .connecting: "Locating machine…"
    case .reconnecting: "Looks like your desktop stayed behind."
    case .connected: "You're not at your desk."
    case .failed: "Looks like your desktop stayed behind."
    }
  }

  static func subtitle(for state: RDPConnectionState) -> String {
    switch state {
    case .disconnected: "Choose a saved machine below to connect."
    case .connecting: "Establishing a secure connection."
    case .reconnecting: "Reconnecting… hang tight."
    case .connected: "Welcome back."
    case .failed(let message): message
    }
  }
}
