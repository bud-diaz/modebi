import Foundation
import Testing
@testable import GnomadCore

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

  @Test func nonLocalHostIsBlockedByDefaultAndAllowedWithOverride() {
    let profile = HostProfile(displayName: "Remote", host: "rdp.example.com", username: "user")
    #expect(RDPConnectionProfile(savedHost: profile).allowNonLocalHost == false)

    var optedIn = profile
    optedIn.allowNonLocalHost = true
    let draft = FreeRDPBookmarkDraft(profile: RDPConnectionProfile(savedHost: optedIn), password: "unused")
    #expect(!draft.isLocalNetworkOnly)
    #expect(draft.allowNonLocalHost)
  }

  @Test func oldSavedProfileWithoutOverrideDecodesWithOverrideOff() throws {
    let json = """
    {"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301","displayName":"Old","host":"old.local","rdpPort":3389,"username":"user","security":0}
    """
    let profile = try JSONDecoder().decode(HostProfile.self, from: Data(json.utf8))
    #expect(profile.allowNonLocalHost == nil)
    #expect(RDPConnectionProfile(savedHost: profile).allowNonLocalHost == false)
  }
}
