import SwiftUI

/// Result of `HostSetupView`'s "Test connection" button. This is a format
/// check (non-empty host, port in range) only -- there is no companion
/// bridge client yet (Task 4.1) to actually probe the host over the
/// network, so this view never claims reachability, only well-formedness.
enum ConnectionTestResult: Equatable {
  case idle
  case valid
  case invalid(String)
}

struct ConnectionTestView: View {
  var result: ConnectionTestResult

  var body: some View {
    switch result {
    case .idle:
      EmptyView()
    case .valid:
      GnomadInlineMessage(text: "Host and port look valid.", tone: .success)
    case .invalid(let message):
      GnomadInlineMessage(text: message, tone: .error)
    }
  }
}
