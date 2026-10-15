import Testing
@testable import ModebiCore

@MainActor
struct RDPClientContractTests {
  @Test func fakeClientConnectsAndDisconnects() async throws {
    let client = FakeRDPClient()
    let profile = RDPConnectionProfile(
      host: "ubuntu.local",
      username: "bud",
      displayName: "Ubuntu"
    )

    #expect(client.state == .disconnected)

    try await client.connect(profile, password: "secret")
    #expect(client.state == .connected)

    await client.disconnect()
    #expect(client.state == .disconnected)
  }

  @Test func fakeClientRecordsKeyboardShortcutsAndResizeRequests() async {
    let client = FakeRDPClient()

    await client.sendKeyboardShortcut(.escape)
    await client.resize(width: 1179, height: 2556)

    #expect(client.sentShortcuts == [.escape])
    #expect(client.requestedSize?.width == 1179)
    #expect(client.requestedSize?.height == 2556)
  }

  @Test func freeRDPAdapterBuildsBookmarkDraftBeforeLaunch() async throws {
    var launchedDraft: FreeRDPBookmarkDraft?
    let client = FreeRDPAdapter(launchSession: { draft, _ in
      launchedDraft = draft
    })
    let profile = RDPConnectionProfile(
      host: "192.168.77.10",
      port: 3390,
      username: "bud",
      displayName: "Ubuntu Lab",
      preferredWidth: 1280,
      preferredHeight: 720
    )

    try await client.connect(profile, password: "secret")

    #expect(client.state == .connecting)
    #expect(launchedDraft?.endpoint == "192.168.77.10:3390")
    #expect(launchedDraft?.username == "bud")
    #expect(launchedDraft?.width == 1280)
    #expect(launchedDraft?.height == 720)
  }

  @Test func realSessionEventsControlStateAndPermitRetry() async throws {
    var sinks: [FreeRDPAdapter.SessionEventSink] = []
    let client = FreeRDPAdapter(launchSession: { _, sink in sinks.append(sink) })
    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")
    try await client.connect(profile, password: "secret")
    #expect(client.state == .connecting)
    try await client.connect(profile, password: "secret")
    #expect(sinks.count == 1)
    sinks[0](.connected)
    #expect(client.state == .connected)
    sinks[0](.disconnected)
    #expect(client.state == .disconnected)
    try await client.connect(profile, password: "secret")
    #expect(sinks.count == 2)
    sinks[0](.connected)
    #expect(client.state == .connecting)
    sinks[1](.failed(message: "login rejected"))
    #expect(client.state == .failed(message: "login rejected"))
  }

  @Test func explicitDisconnectDismissesAndIgnoresLateEvents() async throws {
    var sink: FreeRDPAdapter.SessionEventSink?
    var dismissals = 0
    let client = FreeRDPAdapter(
      launchSession: { _, callback in sink = callback },
      dismissSession: { dismissals += 1 }
    )
    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")
    try await client.connect(profile, password: "secret")
    await client.disconnect()
    #expect(dismissals == 1)
    sink?(.connected)
    #expect(client.state == .disconnected)
  }

  @Test func freeRDPAdapterFailsClosedWhenEngineIsNotLinked() async {
    let client = FreeRDPAdapter()
    let profile = RDPConnectionProfile(
      host: "ubuntu.local",
      username: "bud",
      displayName: "Ubuntu"
    )

    do {
      try await client.connect(profile, password: "secret")
      #expect(Bool(false), "Expected unavailable FreeRDP engine to fail closed")
    } catch let error as FreeRDPAdapterError {
      #expect(error == .engineUnavailable)
      if case .failed = client.state {
        #expect(true)
      } else {
        #expect(Bool(false), "Expected failed client state")
      }
    } catch {
      #expect(Bool(false), "Expected FreeRDPAdapterError")
    }
  }
}
