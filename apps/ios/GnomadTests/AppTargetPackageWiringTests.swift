import GnomadCore
import Testing
@testable import Gnomad

/// The portable logic that used to live directly in this test bundle moved to
/// GnomadCore/GnomadUI (see GnomadCore/Tests/GnomadCoreTests, runnable natively
/// on Linux). This target now only needs to prove the Xcode app target can see
/// the local Swift packages end to end; it is not yet verified by a real
/// `xcodebuild test` run (t640 unreachable at the time of this change).
@Test func appTargetWiresGnomadCoreAndUI() async throws {
  let client = FakeRDPClient()
  #expect(client.state == .disconnected)

  try await client.connect(
    RDPConnectionProfile(host: "ubuntu.local", username: "bud", displayName: "Ubuntu"),
    password: "secret"
  )
  #expect(client.state == .connected)
}
