import Foundation
import Testing
@testable import GnomadCore

@MainActor
struct TerminalCoordinatorTests {
  private let profile = HostProfile(displayName: "Ubuntu", host: "potna.local", username: "bud")

  private func rowText(_ screen: TerminalScreenBuffer, row: Int) -> String {
    String((0..<screen.columns).map { screen[row, $0].character })
  }

  private func makeCoordinator(
    client: FakeGnomadBridgeClient = FakeGnomadBridgeClient(),
    transport: FakeTerminalTransport = FakeTerminalTransport()
  ) -> (TerminalCoordinator, FakeTerminalTransport) {
    let tokenStore = CompanionTokenStore(access: FakeKeychainAccess())
    try? tokenStore.saveToken("fake-token", for: profile.id)
    let coordinator = TerminalCoordinator(client: client, transport: transport, tokenStore: tokenStore)
    return (coordinator, transport)
  }

  @Test func startWithoutAcknowledgementFailsWithoutCallingTheClient() async {
    let client = FakeGnomadBridgeClient()
    let (coordinator, transport) = makeCoordinator(client: client)

    await coordinator.start(host: profile, acknowledgeHostControl: false)

    if case .failed = coordinator.state {
      #expect(true)
    } else {
      #expect(Bool(false), "Expected .failed without acknowledgement")
    }
    #expect(transport.connectCallCount == 0)
  }

  @Test func startSucceedsAndConnectsTheTransport() async {
    let (coordinator, transport) = makeCoordinator()

    await coordinator.start(host: profile, acknowledgeHostControl: true)

    #expect(coordinator.state == .connected)
    #expect(transport.connectCallCount == 1)
  }

  @Test func receivedBytesRenderOntoTheScreenBuffer() async {
    let (coordinator, transport) = makeCoordinator()
    await coordinator.start(host: profile, acknowledgeHostControl: true)

    transport.simulateReceive(Data("hello\r\n".utf8))
    transport.simulateReceive(Data("world\r\n".utf8))

    #expect(rowText(coordinator.screen, row: 0).hasPrefix("hello"))
    #expect(rowText(coordinator.screen, row: 1).hasPrefix("world"))
  }

  @Test func cursorPositionQueryIsHiddenAndReceivesTheRealTrackedPosition() async {
    let (coordinator, transport) = makeCoordinator()
    await coordinator.start(host: profile, acknowledgeHostControl: true)

    transport.simulateReceive(Data("\u{1B}[3;5H\u{1B}[6nPS prompt> ".utf8))
    await Task.yield()

    #expect(rowText(coordinator.screen, row: 2).hasPrefix("    PS prompt>"))
    #expect(transport.sentData == [Data("\u{1B}[3;5R".utf8)])
  }

  @Test func sendOnlyWorksWhileConnected() async {
    let (coordinator, transport) = makeCoordinator()

    await coordinator.send("pwd")
    #expect(transport.sentData.isEmpty)

    await coordinator.start(host: profile, acknowledgeHostControl: true)
    await coordinator.send("pwd")

    #expect(transport.sentData == [Data("pwd\n".utf8)])
  }

  @Test func transportCloseWithErrorMarksFailed() async {
    let (coordinator, transport) = makeCoordinator()
    await coordinator.start(host: profile, acknowledgeHostControl: true)

    transport.simulateClose(GnomadBridgeError.network("socket closed"))

    if case .failed = coordinator.state {
      #expect(true)
    } else {
      #expect(Bool(false), "Expected .failed after an errored close")
    }
  }

  @Test func transportCloseWithoutErrorReturnsToIdle() async {
    let (coordinator, transport) = makeCoordinator()
    await coordinator.start(host: profile, acknowledgeHostControl: true)

    transport.simulateClose(nil)

    #expect(coordinator.state == .idle)
  }

  @Test func stopDisconnectsAndClearsOutput() async {
    let (coordinator, transport) = makeCoordinator()
    await coordinator.start(host: profile, acknowledgeHostControl: true)
    transport.simulateReceive(Data("some output".utf8))

    await coordinator.stop()

    #expect(transport.disconnectCallCount == 1)
    #expect(coordinator.state == .idle)
    #expect(rowText(coordinator.screen, row: 0).trimmingCharacters(in: .whitespaces).isEmpty)
  }

  @Test func startWithoutPairingFailsWithoutCallingTheTransport() async {
    let client = FakeGnomadBridgeClient()
    let transport = FakeTerminalTransport()
    let tokenStore = CompanionTokenStore(access: FakeKeychainAccess())
    let coordinator = TerminalCoordinator(client: client, transport: transport, tokenStore: tokenStore)

    await coordinator.start(host: profile, acknowledgeHostControl: true)

    if case .failed = coordinator.state {
      #expect(true)
    } else {
      #expect(Bool(false), "Expected .failed without a stored token")
    }
    #expect(transport.connectCallCount == 0)
  }
}
