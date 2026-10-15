import Testing
@testable import ModebiCore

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

  @Test func coordinatorObservesSessionEventsWithoutDuplicateForegroundLaunch() async {
    var sinks: [FreeRDPAdapter.SessionEventSink] = []
    let client = FreeRDPAdapter(launchSession: { _, sink in sinks.append(sink) })
    let coordinator = ConnectionCoordinator(client: client)
    await coordinator.connect(profile, password: "secret")
    #expect(coordinator.state == .connecting)
    await coordinator.handleScenePhase(.active)
    #expect(sinks.count == 1)
    sinks[0](.connected)
    #expect(coordinator.state == .connected)
    sinks[0](.disconnected)
    #expect(coordinator.state == .disconnected)
    await coordinator.handleScenePhase(.active)
    #expect(sinks.count == 2)
    sinks[1](.failed(message: "bad password"))
    #expect(coordinator.state == .failed(message: "bad password"))
  }
}
