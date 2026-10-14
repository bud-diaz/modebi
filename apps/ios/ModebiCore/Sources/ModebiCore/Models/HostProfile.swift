import Foundation

public struct HostProfile: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var displayName: String
  public var host: String
  public var rdpPort: Int
  public var username: String
  public var security: RDPConnectionSecurity
  public var bridgePort: Int?

  public init(
    id: UUID = UUID(),
    displayName: String,
    host: String,
    rdpPort: Int = 3389,
    username: String,
    security: RDPConnectionSecurity = .automatic,
    bridgePort: Int? = nil
  ) {
    self.id = id
    self.displayName = displayName
    self.host = host
    self.rdpPort = rdpPort
    self.username = username
    self.security = security
    self.bridgePort = bridgePort
  }
}
