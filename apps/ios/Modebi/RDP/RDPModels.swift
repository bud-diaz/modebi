import Foundation

enum RDPConnectionSecurity: Int, CaseIterable, Equatable, Sendable, Codable, Identifiable {
  case automatic = 0
  case rdp = 1
  case tls = 2
  case nla = 3

  var id: Int { rawValue }

  var title: String {
    switch self {
    case .automatic: "Automatic"
    case .rdp: "RDP"
    case .tls: "TLS"
    case .nla: "NLA"
    }
  }
}

struct RDPConnectionProfile: Equatable, Sendable, Codable {
  var host: String
  var port: Int
  var username: String
  var displayName: String
  var preferredWidth: Int
  var preferredHeight: Int
  var security: RDPConnectionSecurity

  init(
    host: String,
    port: Int = 3389,
    username: String,
    displayName: String,
    preferredWidth: Int = 1179,
    preferredHeight: Int = 2556,
    security: RDPConnectionSecurity = .automatic
  ) {
    self.host = host
    self.port = port
    self.username = username
    self.displayName = displayName
    self.preferredWidth = preferredWidth
    self.preferredHeight = preferredHeight
    self.security = security
  }
}

enum RDPConnectionState: Equatable, Sendable {
  case disconnected
  case connecting
  case connected
  case reconnecting
  case failed(message: String)
}

enum RDPKeyboardShortcut: Equatable, Sendable {
  case escape
  case tab
  case enter
  case arrowUp
  case arrowDown
  case arrowLeft
  case arrowRight
  case ctrlAltDelete
  case custom([String])
}
