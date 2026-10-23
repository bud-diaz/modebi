import Testing
@testable import GnomadCore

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

  @Test func boundedRetriesGiveUpAndSetRetryExhausted() async {
    struct AlwaysFails: Error {}
    var attempts = 0
    let client = FreeRDPAdapter(launchSession: { _, _ in
      attempts += 1
      throw AlwaysFails()
    })
    let coordinator = ConnectionCoordinator(client: client, maxReconnectAttempts: 2, reconnectDelay: { _ in })

    await coordinator.connect(profile, password: "secret")
    #expect(attempts == 1)
    #expect(!coordinator.retryExhausted)

    await coordinator.handleScenePhase(.active)
    #expect(attempts == 2)
    #expect(!coordinator.retryExhausted)

    await coordinator.handleScenePhase(.active)
    #expect(attempts == 3)
    #expect(coordinator.retryExhausted)

    await coordinator.handleScenePhase(.active)
    #expect(attempts == 3)
  }

  @Test func boundedRetriesCountAsyncFailuresReportedAfterLaunchSessionReturns() async {
    // Mirrors the real FreeRDPAdapter/GnomadFreeRDPLauncher pattern: launchSession presents
    // a modal and returns immediately without throwing; the real success/failure arrives
    // later via the captured sink, not via connect() throwing. A device test against a
    // genuinely unreachable host caught a bug where this path never counted toward the
    // retry budget at all, because bookkeeping lived only in reconnect()'s do/catch.
    var sinks: [FreeRDPAdapter.SessionEventSink] = []
    let client = FreeRDPAdapter(launchSession: { _, sink in sinks.append(sink) })
    let coordinator = ConnectionCoordinator(client: client, maxReconnectAttempts: 2, reconnectDelay: { _ in })

    await coordinator.connect(profile, password: "secret")
    sinks[0](.failed(message: "unreachable"))
    #expect(!coordinator.retryExhausted)

    await coordinator.handleScenePhase(.active)
    sinks[1](.failed(message: "unreachable"))
    #expect(!coordinator.retryExhausted)

    await coordinator.handleScenePhase(.active)
    sinks[2](.failed(message: "unreachable"))
    #expect(coordinator.retryExhausted)

    await coordinator.handleScenePhase(.active)
    #expect(sinks.count == 3)
  }

  @Test func retryNowResetsExhaustionAndReconnects() async {
    struct AlwaysFails: Error {}
    var shouldFail = true
    let client = FreeRDPAdapter(launchSession: { _, sink in
      if shouldFail { throw AlwaysFails() }
      sink(.connected)
    })
    let coordinator = ConnectionCoordinator(client: client, maxReconnectAttempts: 1, reconnectDelay: { _ in })

    await coordinator.connect(profile, password: "secret")
    await coordinator.handleScenePhase(.active)
    #expect(coordinator.retryExhausted)

    shouldFail = false
    await coordinator.retryNow()
    #expect(!coordinator.retryExhausted)
    #expect(coordinator.state == .connected)
  }

  @Test func backgroundThenRepeatedActiveDoesNotDoubleLaunch() async {
    var sinks: [FreeRDPAdapter.SessionEventSink] = []
    let client = FreeRDPAdapter(launchSession: { _, sink in sinks.append(sink) })
    let coordinator = ConnectionCoordinator(client: client, reconnectDelay: { _ in })

    await coordinator.connect(profile, password: "secret")
    #expect(sinks.count == 1)
    sinks[0](.connected)
    #expect(coordinator.state == .connected)

    await coordinator.handleScenePhase(.background)
    #expect(coordinator.state == .reconnecting)

    await coordinator.handleScenePhase(.active)
    #expect(sinks.count == 2)
    await coordinator.handleScenePhase(.active)
    await coordinator.handleScenePhase(.active)
    #expect(sinks.count == 2)
  }

  @Test func noSimultaneousSessionPresentationsWhenConnectCalledTwiceConcurrently() async {
    var sinks: [FreeRDPAdapter.SessionEventSink] = []
    let client = FreeRDPAdapter(launchSession: { _, sink in sinks.append(sink) })
    let coordinator = ConnectionCoordinator(client: client)

    async let first: Void = coordinator.connect(profile, password: "secret")
    async let second: Void = coordinator.connect(profile, password: "secret")
    _ = await (first, second)

    #expect(sinks.count == 1)
  }

  @Test func explicitEndPreventsAutoReconnectAfterBackground() async {
    var sinks: [FreeRDPAdapter.SessionEventSink] = []
    let client = FreeRDPAdapter(launchSession: { _, sink in sinks.append(sink) })
    let coordinator = ConnectionCoordinator(client: client)

    await coordinator.connect(profile, password: "secret")
    sinks[0](.connected)
    await coordinator.forceDisconnect()
    #expect(coordinator.state == .disconnected)

    await coordinator.handleScenePhase(.active)
    #expect(coordinator.state == .disconnected)
    #expect(sinks.count == 1)
  }

  @Test func coordinatorForwardsKeyboardToggleToClient() async {
    let client = FakeRDPClient()
    let coordinator = ConnectionCoordinator(client: client)

    await coordinator.toggleKeyboard()
    #expect(client.keyboardToggleCount == 0)

    await coordinator.connect(profile, password: "secret")
    await coordinator.toggleKeyboard()
    #expect(client.keyboardToggleCount == 1)
  }

  @Test func coordinatorForwardsKeyboardShortcutToClient() async {
    let client = FakeRDPClient()
    let coordinator = ConnectionCoordinator(client: client)

    await coordinator.sendKeyboardShortcut(.escape)
    #expect(client.sentShortcuts.isEmpty)

    await coordinator.connect(profile, password: "secret")
    await coordinator.sendKeyboardShortcut(.escape)
    #expect(client.sentShortcuts == [.escape])
  }
}
