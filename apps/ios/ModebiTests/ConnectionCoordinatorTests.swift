import SwiftUI
import Testing
@testable import Modebi

@MainActor
struct ConnectionCoordinatorTests {
  private let profile = RDPConnectionProfile(
    host: "ubuntu.local",
    username: "bud",
    displayName: "Ubuntu"
  )

  @Test func connectMovesThroughConnectedState() async {
    let client = FakeRDPClient()
    let coordinator = ConnectionCoordinator(client: client)

    await coordinator.connect(profile, password: "secret")

    #expect(coordinator.userWantsConnection)
    #expect(coordinator.state == .connected)
  }

  @Test func foregroundReconnectsAfterTransientFailure() async {
    let client = FakeRDPClient()
    let coordinator = ConnectionCoordinator(client: client)

    client.failNextConnect = true
    await coordinator.connect(profile, password: "secret")

    if case .failed = coordinator.state {
      #expect(true)
    } else {
      #expect(Bool(false), "Expected initial connect failure")
    }

    await coordinator.handleScenePhase(.active)

    #expect(coordinator.state == .connected)
  }

  @Test func forceDisconnectClearsUserIntent() async {
    let client = FakeRDPClient()
    let coordinator = ConnectionCoordinator(client: client)

    await coordinator.connect(profile, password: "secret")
    await coordinator.forceDisconnect()

    #expect(!coordinator.userWantsConnection)
    #expect(coordinator.state == .disconnected)
  }
}
