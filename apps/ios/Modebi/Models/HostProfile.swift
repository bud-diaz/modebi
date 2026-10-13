import Foundation

struct HostProfile: Codable, Equatable, Identifiable, Sendable {
  var id: UUID
  var displayName: String
  var host: String
  var rdpPort: Int
  var bridgePort: Int?

  init(
    id: UUID = UUID(),
    displayName: String,
    host: String,
    rdpPort: Int = 3389,
    bridgePort: Int? = nil
  ) {
    self.id = id
    self.displayName = displayName
    self.host = host
    self.rdpPort = rdpPort
    self.bridgePort = bridgePort
  }
}
