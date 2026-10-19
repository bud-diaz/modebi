import Foundation
import Testing
@testable import ModebiCore

struct PortraitProfileTests {
  @Test func savedHostWithNoLiveViewportFallsBackToConservativeFramebuffer() {
    let host = HostProfile(displayName: "Potna", host: "potna.local", username: "bud")
    let profile = RDPConnectionProfile(savedHost: host)
    let draft = FreeRDPBookmarkDraft(profile: profile, password: "test")

    #expect(draft.width == 1170)
    #expect(draft.height == 2298)
    #expect(draft.width % 2 == 0)
    #expect(draft.height % 2 == 0)
    #expect(profile.host == host.host)
  }

  @Test func savedHostWithNoExplicitSizeUsesLiveViewerPixelSize() {
    let host = HostProfile(displayName: "Potna", host: "potna.local", username: "bud")
    let profile = RDPConnectionProfile(savedHost: host, viewerPixelSize: (width: 1170, height: 2460))

    #expect(profile.preferredWidth == 1170)
    #expect(profile.preferredHeight == 2460)
  }

  @Test func explicitSavedHostGeometrySurvivesRoundTripAndSelectionEvenWithViewerPixelSize() throws {
    let host = HostProfile(displayName: "Custom", host: "ubuntu.local", username: "bud",
                           preferredWidth: 1600, preferredHeight: 900)
    let restored = try JSONDecoder().decode(HostProfile.self, from: JSONEncoder().encode(host))
    let profile = RDPConnectionProfile(savedHost: restored, viewerPixelSize: (width: 1170, height: 2460))
    #expect(profile.preferredWidth == 1600)
    #expect(profile.preferredHeight == 900)
  }

  @Test func olderSavedHostWithoutGeometryStillDecodes() throws {
    let host = HostProfile(displayName: "Old", host: "ubuntu.local", username: "bud")
    let encoded = try JSONEncoder().encode(host)
    let restored = try JSONDecoder().decode(HostProfile.self, from: encoded)
    #expect(restored.preferredWidth == nil)
    #expect(restored.preferredHeight == nil)
    #expect(RDPConnectionProfile(savedHost: restored).preferredHeight == 2298)
  }
}
