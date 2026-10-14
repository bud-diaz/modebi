import ModebiCore
import Testing
@testable import Modebi

/// The portable logic that used to live directly in this test bundle moved to
/// ModebiCore/ModebiUI (see ModebiCore/Tests/ModebiCoreTests, runnable natively
/// on Linux). This target now only needs to prove the Xcode app target can see
/// the local Swift packages end to end; it is not yet verified by a real
/// `xcodebuild test` run (t640 unreachable at the time of this change).
@Test func appTargetWiresModebiCoreAndUI() async throws {
  let client = FakeRDPClient()
  #expect(client.state == .disconnected)

  try await client.connect(
    RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu"),
    password: "secret"
  )
  #expect(client.state == .connected)
}
