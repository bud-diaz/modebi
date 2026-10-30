import Foundation
import Testing
@testable import GnomadCore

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

  @Test func fakeClientRecordsKeyboardShortcutsAndResizeRequests() async throws {
    let client = FakeRDPClient()
    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")
    try await client.connect(profile, password: "secret")

    await client.sendKeyboardShortcut(.escape)
    await client.sendKeyboardShortcut(.superShiftLeft)
    await client.sendKeyboardShortcut(.superShiftRight)
    await client.resize(width: 1179, height: 2556)

    #expect(client.sentShortcuts == [.escape, .superShiftLeft, .superShiftRight])
    #expect(client.requestedViewportSize?.width == 1179)
    #expect(client.requestedViewportSize?.height == 2556)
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

  @Test func resizeWhileConnectedRecordsViewportSize() async throws {
    var sink: FreeRDPAdapter.SessionEventSink?
    let client = FreeRDPAdapter(launchSession: { _, callback in sink = callback })
    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")
    try await client.connect(profile, password: "secret")
    sink?(.connected)

    await client.resize(width: 390, height: 844)

    #expect(client.requestedViewportSize?.width == 390)
    #expect(client.requestedViewportSize?.height == 844)
  }

  @Test func resizeForwardsOnlyWhileConnected() async throws {
    var sink: FreeRDPAdapter.SessionEventSink?
    var forwarded: [(Int, Int)] = []
    let client = FreeRDPAdapter(launchSession: { _, callback in sink = callback }, resizeSession: { w, h in forwarded.append((w, h)) })
    await client.resize(width: 600, height: 1200)
    try await client.connect(RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu"), password: "secret")
    sink?(.connected)
    await client.resize(width: 600, height: 1200)
    await client.disconnect()
    await client.resize(width: 1200, height: 600)
    #expect(forwarded.count == 1)
    #expect(forwarded.first?.0 == 600)
  }

  @Test func setSecureDesktopActiveForwardsOnlyWhileConnected() async throws {
    var sink: FreeRDPAdapter.SessionEventSink?
    var forwarded: [Bool] = []
    let client = FreeRDPAdapter(
      launchSession: { _, callback in sink = callback },
      setSecureDesktopActiveOnSession: { active in forwarded.append(active) }
    )
    await client.setSecureDesktopActive(true)
    try await client.connect(RDPConnectionProfile(host: "windows.local", username: "bud", displayName: "RWMedia"), password: "secret")
    sink?(.connected)
    await client.setSecureDesktopActive(true)
    await client.setSecureDesktopActive(false)
    await client.disconnect()
    await client.setSecureDesktopActive(true)
    #expect(forwarded == [true, false])
  }

  @Test func resizeIgnoredWhenNotConnected() async throws {
    var sink: FreeRDPAdapter.SessionEventSink?
    let client = FreeRDPAdapter(launchSession: { _, callback in sink = callback })
    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")

    await client.resize(width: 390, height: 844)
    #expect(client.requestedViewportSize == nil)

    try await client.connect(profile, password: "secret")
    sink?(.connected)
    sink?(.disconnected)

    await client.resize(width: 390, height: 844)
    #expect(client.requestedViewportSize == nil)
  }

  @Test func keyboardToggleAndShortcutsOnlyReachActiveSessionWhileConnected() async throws {
    var toggles = 0
    var shortcuts: [RDPKeyboardShortcut] = []
    var sink: FreeRDPAdapter.SessionEventSink?
    let client = FreeRDPAdapter(
      launchSession: { _, callback in sink = callback },
      toggleKeyboard: { toggles += 1 },
      sendShortcut: { shortcuts.append($0) }
    )
    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")

    // Before connecting: dropped, not queued.
    await client.toggleKeyboard()
    await client.sendKeyboardShortcut(.escape)
    #expect(toggles == 0)
    #expect(shortcuts.isEmpty)

    try await client.connect(profile, password: "secret")
    sink?(.connected)

    await client.toggleKeyboard()
    await client.sendKeyboardShortcut(.tab)
    #expect(toggles == 1)
    #expect(shortcuts == [.tab])

    await client.disconnect()

    // After disconnecting: dropped again, not queued for a future unrelated connection.
    await client.toggleKeyboard()
    await client.sendKeyboardShortcut(.enter)
    #expect(toggles == 1)
    #expect(shortcuts == [.tab])
  }

  @Test func customShortcutIsNotYetTransported() async throws {
    var shortcuts: [RDPKeyboardShortcut] = []
    var sink: FreeRDPAdapter.SessionEventSink?
    let client = FreeRDPAdapter(
      launchSession: { _, callback in sink = callback },
      sendShortcut: { shortcuts.append($0) }
    )
    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")
    try await client.connect(profile, password: "secret")
    sink?(.connected)

    await client.sendKeyboardShortcut(.custom(["ctrl", "shift", "t"]))

    #expect(shortcuts.isEmpty)
  }

  @Test func defaultInputModeIsDirectTouchForBothClients() async {
    #expect(FakeRDPClient().inputMode == .directTouch)
    #expect(FreeRDPAdapter().inputMode == .directTouch)
  }

  @Test func inputModePassesIntoBookmarkDraftForNextSession() async throws {
    var launchedDraft: FreeRDPBookmarkDraft?
    let client = FreeRDPAdapter(launchSession: { draft, _ in launchedDraft = draft })
    await client.setInputMode(.mouseCompatibility)
    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")
    try await client.connect(profile, password: "secret")

    #expect(launchedDraft?.inputMode == .mouseCompatibility)
  }

  @Test func pinnedFingerprintLookupOverridesCertificatePolicyForThatProfile() async throws {
    var launchedDraft: FreeRDPBookmarkDraft?
    let profileID = UUID()
    let client = FreeRDPAdapter(
      certificatePolicy: .prompt,
      launchSession: { draft, _ in launchedDraft = draft },
      pinnedFingerprintLookup: { profile in profile.id == profileID ? "AA:BB:CC" : nil }
    )
    let profile = RDPConnectionProfile(id: profileID, host: "windows.local", username: "bud", displayName: "Windows")
    try await client.connect(profile, password: "secret")

    #expect(launchedDraft?.certificatePolicy == .pinnedSHA256("AA:BB:CC"))
  }

  @Test func noStoredPinFallsBackToTheAdapterCertificatePolicy() async throws {
    var launchedDraft: FreeRDPBookmarkDraft?
    let client = FreeRDPAdapter(
      certificatePolicy: .prompt,
      launchSession: { draft, _ in launchedDraft = draft },
      pinnedFingerprintLookup: { _ in nil }
    )
    let profile = RDPConnectionProfile(id: UUID(), host: "unpaired.local", username: "bud", displayName: "Unpaired")
    try await client.connect(profile, password: "secret")

    #expect(launchedDraft?.certificatePolicy == .prompt)
  }

  @Test func liveModeChangeOnlyReachesSessionWhileConnected() async throws {
    var sink: FreeRDPAdapter.SessionEventSink?
    var liveChanges: [RDPInputMode] = []
    let client = FreeRDPAdapter(
      launchSession: { _, callback in sink = callback },
      setInputModeOnSession: { mode in liveChanges.append(mode) }
    )

    // Before connecting: recorded as the new default, not forwarded live.
    await client.setInputMode(.mouseCompatibility)
    #expect(client.inputMode == .mouseCompatibility)
    #expect(liveChanges.isEmpty)

    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")
    try await client.connect(profile, password: "secret")
    sink?(.connected)

    await client.setInputMode(.directTouch)
    #expect(liveChanges == [.directTouch])

    await client.disconnect()
    await client.setInputMode(.mouseCompatibility)
    #expect(liveChanges == [.directTouch])
  }

  @Test func touchTransportResetsToNegotiatingOnConnectAndDisconnect() async throws {
    var sink: FreeRDPAdapter.SessionEventSink?
    let client = FreeRDPAdapter(launchSession: { _, callback in sink = callback })
    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")
    #expect(client.touchTransport == .negotiating)

    try await client.connect(profile, password: "secret")
    sink?(.connected)
    sink?(.touchTransport(.nativeRDPEI(version: 1, features: 3)))
    #expect(client.touchTransport == .nativeRDPEI(version: 1, features: 3))

    await client.disconnect()
    #expect(client.touchTransport == .negotiating)
  }

  @Test func staleSessionCannotReportTouchTransportAfterSupersededConnect() async throws {
    var sinks: [FreeRDPAdapter.SessionEventSink] = []
    let client = FreeRDPAdapter(launchSession: { _, sink in sinks.append(sink) })
    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")

    try await client.connect(profile, password: "secret")
    sinks[0](.connected)
    await client.disconnect()
    try await client.connect(profile, password: "secret")
    #expect(sinks.count == 2)

    sinks[1](.connected)
    // A late event from the superseded first attempt must never reach live state.
    sinks[0](.touchTransport(.nativeRDPEI(version: 1, features: 0)))
    #expect(client.touchTransport == .negotiating)

    sinks[1](.touchTransport(.absoluteMouseFallback(reason: "RDPEI not negotiated")))
    #expect(client.touchTransport == .absoluteMouseFallback(reason: "RDPEI not negotiated"))
  }

  @Test func connectionCoordinatorForwardsInputModeAndTouchTransport() async throws {
    var sink: FreeRDPAdapter.SessionEventSink?
    var liveChanges: [RDPInputMode] = []
    let client = FreeRDPAdapter(
      launchSession: { _, callback in sink = callback },
      setInputModeOnSession: { mode in liveChanges.append(mode) }
    )
    let coordinator = ConnectionCoordinator(client: client)
    #expect(coordinator.inputMode == .directTouch)
    #expect(coordinator.touchTransport == .negotiating)

    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")
    await coordinator.connect(profile, password: "secret")
    sink?(.connected)
    sink?(.touchTransport(.nativeRDPEI(version: 1, features: 0)))
    #expect(coordinator.touchTransport == .nativeRDPEI(version: 1, features: 0))

    await coordinator.setInputMode(.mouseCompatibility)
    #expect(coordinator.inputMode == .mouseCompatibility)
    #expect(liveChanges == [.mouseCompatibility])
  }

  @Test func fakeClientRecordsLiveModeChangesOnlyWhileConnected() async throws {
    let client = FakeRDPClient()
    let profile = RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu")

    await client.setInputMode(.mouseCompatibility)
    #expect(client.inputModeChangesWhileConnected.isEmpty)

    try await client.connect(profile, password: "secret")
    client.simulateTouchTransport(.nativeRDPEI(version: 1, features: 0))
    await client.setInputMode(.directTouch)
    #expect(client.inputModeChangesWhileConnected == [.directTouch])
    #expect(client.touchTransport == .nativeRDPEI(version: 1, features: 0))

    await client.disconnect()
    #expect(client.touchTransport == .negotiating)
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

  @Test func freeRDPAdapterRejectsNonLocalHostWithoutExplicitTrust() async {
    let client = FreeRDPAdapter(launchSession: { _, _ in })
    let profile = RDPConnectionProfile(host: "example.com", username: "bud", displayName: "Public Host")

    do {
      try await client.connect(profile, password: "secret")
      #expect(Bool(false), "Expected non-local host without pairing to be rejected")
    } catch let error as FreeRDPAdapterError {
      #expect(error == .nonLocalHostRequiresExplicitTrust("example.com"))
    } catch {
      #expect(Bool(false), "Expected FreeRDPAdapterError")
    }
  }

  @Test func freeRDPAdapterTrustsNonLocalHostWhenPaired() async throws {
    var launchedDraft: FreeRDPBookmarkDraft?
    let client = FreeRDPAdapter(launchSession: { draft, _ in launchedDraft = draft })
    let profile = RDPConnectionProfile(
      host: "example.com",
      username: "bud",
      displayName: "Public Host",
      isTrustedViaPairing: true
    )

    try await client.connect(profile, password: "secret")

    #expect(client.state == .connecting)
    #expect(launchedDraft?.isTrustedViaPairing == true)
  }
}
