import Testing
@testable import ModebiCore

@Suite struct HostScopeTests {
  private func isAllowed(_ host: String) -> Bool {
    FreeRDPBookmarkDraft(profile: RDPConnectionProfile(host: host, port: 3390, username: "user", displayName: "host"), password: "unused").isLocalNetworkOnly
  }

  @Test func allowsTailscaleCGNATAddress() {
    #expect(isAllowed("100.114.196.114"))
  }

  @Test func allowsTailscaleMagicDNSHostname() {
    #expect(isAllowed("potna.tail88a859.ts.net"))
    #expect(!isAllowed("ts.net"))
  }

  @Test func rejectsLookalikePrivateAddress() {
    #expect(!isAllowed("10.evil.example"))
    #expect(!isAllowed("10.999.1.1"))
    #expect(!isAllowed("192.168.1.999"))
  }

  @Test func rejectsPublicAddress() {
    #expect(!isAllowed("8.8.8.8"))
  }
}
