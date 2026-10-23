import Foundation

/// Error-surfacing rule from the Phase 4 plan: hosts errors must become
/// user-readable states, not raw `Error` descriptions. `.unauthorized`
/// collapses `modebid`'s `401 missing_token`/`403 invalid_token` (see
/// `host/modebid/src/auth.rs`) into one case, since both mean "re-pair,"
/// not two different recoveries.
public enum ModebiBridgeError: Error, Equatable {
  case unauthorized
  case network(String)
  case decoding(String)
  case server(status: Int, error: String, message: String)
}

extension ModebiBridgeError {
  public var userMessage: String {
    switch self {
    case .unauthorized:
      "GNOMAD Host no longer recognizes this device. Pair again."
    case .network:
      "Couldn't reach GNOMAD Host. Check the connection and try again."
    case .decoding:
      "GNOMAD Host sent an unexpected response."
    case .server(_, _, let message):
      message
    }
  }

  /// Shared by every coordinator (`CompanionCoordinator`, `FilesCoordinator`,
  /// `TerminalCoordinator`) that surfaces `lastError` from a thrown `Error`:
  /// pass a `ModebiBridgeError` through unchanged, wrap anything else
  /// (transport failures, decoding, etc.) as `.network`.
  public static func wrapping(_ error: Error) -> ModebiBridgeError {
    (error as? ModebiBridgeError) ?? .network(error.localizedDescription)
  }
}
