import Foundation

public enum RDPConnectionSecurity: Int, CaseIterable, Equatable, Sendable, Codable, Identifiable {
  case automatic = 0
  case rdp = 1
  case tls = 2
  case nla = 3

  public var id: Int { rawValue }

  public var title: String {
    switch self {
    case .automatic: "Automatic"
    case .rdp: "RDP"
    case .tls: "TLS"
    case .nla: "NLA"
    }
  }
}

public struct RDPConnectionProfile: Equatable, Sendable, Codable {
  public var host: String
  public var port: Int
  public var username: String
  public var displayName: String
  public var preferredWidth: Int
  public var preferredHeight: Int
  public var security: RDPConnectionSecurity

  public init(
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

public enum RDPConnectionState: Equatable, Sendable {
  case disconnected
  case connecting
  case connected
  case reconnecting
  case failed(message: String)
}

public enum RDPKeyboardShortcut: Equatable, Sendable {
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
