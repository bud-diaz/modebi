import Foundation
import Testing
@testable import ModebiUI

struct GnomadPresentationTests {
  @Test func aboutVersionShowsMarketingVersionOnly() {
    #expect(SetupScreen.appVersion(in: [
      "CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "45"
    ]) == "0.1.0")
    #expect(SetupScreen.appVersion(in: ["CFBundleVersion": "45"]) == "–")
  }

  @Test func productLinkUsesCanonicalHTTPSPath() {
    #expect(GnomadLinks.productPage.scheme == "https")
    #expect(GnomadLinks.productPage.host == "www.paperweighthq.com")
    #expect(GnomadLinks.productPage.path == "/gnomad")
  }
}
