import ModebiCore
import SwiftUI

public enum ModebiTab: Hashable {
  case home
  case desktop
  case settings
}

@Observable
@MainActor
public final class ModebiAppState {
  public var selectedTab: ModebiTab = .home
  public var rdpState: RDPConnectionState = .disconnected
  public var inputMode: InputMode = .directTouch
  public var hostProfile: HostProfile?
  public let connectionCoordinator: ConnectionCoordinator

  public init(client: RDPClient) {
    self.connectionCoordinator = ConnectionCoordinator(client: client)
  }
}
