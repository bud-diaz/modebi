import SwiftUI

/// The two destructive-adjacent desktop controls: disconnecting the phone
/// (always available -- pure client-side, `ConnectionCoordinator.
/// forceDisconnect()` needs no host endpoint at all) and terminating the
/// host session (capability-gated, permanently disabled in MVP -- see
/// `docs/2026-10-15_113809-modebi-phase-4-implementation-plan.md`'s Task
/// 4.4 for why: GRD mirrors the host user's own live desktop, so there's
/// no separate remote-only session to end). Wired to the real
/// `sessionControl` capability string rather than hardcoded `false`, so it
/// flips on automatically if a later release adds real support.
struct SessionControlsView: View {
  var sessionControlSupport: String?
  var onDisconnect: () -> Void

  private var isTerminateSupported: Bool {
    sessionControlSupport == "supported"
  }

  private var terminateUnavailableReason: String {
    guard let sessionControlSupport else {
      return "Pair with GNOMAD Host to see session controls."
    }
    return sessionControlSupport == "supported"
      ? ""
      : "Terminating the session isn't supported by this host."
  }

  var body: some View {
    HStack(spacing: 10) {
      Button(role: .destructive, action: onDisconnect) {
        Label("Disconnect", systemImage: "xmark.circle")
      }
      .tint(GnomadPalette.statusError)

      Button(role: .destructive) {
        // Unreachable in MVP: isTerminateSupported is always false.
      } label: {
        Label("Terminate Session", systemImage: "poweroff")
      }
      .tint(GnomadPalette.statusError)
      .disabled(!isTerminateSupported)
      .help(terminateUnavailableReason)
    }
  }
}
