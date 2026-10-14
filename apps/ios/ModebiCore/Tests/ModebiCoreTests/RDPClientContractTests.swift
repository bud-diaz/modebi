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
    let client = FreeRDPAdapter(launchSession: { draft in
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

    #expect(client.state == .connected)
    #expect(launchedDraft?.endpoint == "192.168.77.10:3390")
    #expect(launchedDraft?.username == "bud")
    #expect(launchedDraft?.width == 1280)
    #expect(launchedDraft?.height == 720)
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
