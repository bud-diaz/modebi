import Foundation
import Testing
@testable import ModebiCore

struct NotDeskPortraitPresetTests {
  @Test func allPresetsMapToDocumentedPixelSizes() {
    #expect(NotDeskPortraitPreset.classic.width == 720)
    #expect(NotDeskPortraitPreset.classic.height == 1280)
    #expect(NotDeskPortraitPreset.balanced.width == 720)
    #expect(NotDeskPortraitPreset.balanced.height == 1560)
    #expect(NotDeskPortraitPreset.tall.width == 720)
    #expect(NotDeskPortraitPreset.tall.height == 1600)
  }

  @Test func allPresetsAreStrictlyPortraitEvenAndInBridgeBounds() {
    for preset in NotDeskPortraitPreset.allCases {
      #expect(preset.width < preset.height)
      #expect(preset.width % 2 == 0)
      #expect(preset.height % 2 == 0)
      #expect((200...4096).contains(preset.width))
      #expect((200...4096).contains(preset.height))
    }
  }

  @Test func defaultPresetIsBalanced() {
    #expect(NotDeskPortraitPreset.defaultPreset == .balanced)
  }

  @Test func legacyHostProfileWithoutPresetKeyStillDecodes() throws {
    let legacyJSON = """
    {"id":"\(UUID().uuidString)","displayName":"Potna","host":"potna.local","rdpPort":3389,"username":"bud","security":0}
    """.data(using: .utf8)!
    let restored = try JSONDecoder().decode(HostProfile.self, from: legacyJSON)
    #expect(restored.notDeskPortraitPreset == nil)
    #expect((restored.notDeskPortraitPreset ?? .defaultPreset) == .balanced)
  }

  @Test func savedPresetChoiceSurvivesJSONRoundTrip() throws {
    var host = HostProfile(displayName: "Potna", host: "potna.local", username: "bud")
    host.notDeskPortraitPreset = .tall
    let restored = try JSONDecoder().decode(HostProfile.self, from: JSONEncoder().encode(host))
    #expect(restored.notDeskPortraitPreset == .tall)
  }

  @Test func resolverUsesMatchingProfilesPreset() {
    var host = HostProfile(displayName: "Potna", host: "potna.local", username: "bud")
    host.notDeskPortraitPreset = .classic
    let size = NotDeskPortraitPreset.notDeskRequestSize(for: host, connectingHost: "potna.local")
    #expect(size.width == 720)
    #expect(size.height == 1280)
  }

  @Test func resolverFallsBackToDefaultForMatchingProfileWithNoPreset() {
    let host = HostProfile(displayName: "Potna", host: "potna.local", username: "bud")
    let size = NotDeskPortraitPreset.notDeskRequestSize(for: host, connectingHost: "potna.local")
    #expect(size.height == NotDeskPortraitPreset.defaultPreset.height)
  }

  @Test func resolverMatchesTailscaleHostFallback() {
    var host = HostProfile(displayName: "Potna", host: "potna.local", tailscaleHost: "100.64.0.5", username: "bud")
    host.notDeskPortraitPreset = .tall
    let size = NotDeskPortraitPreset.notDeskRequestSize(for: host, connectingHost: "100.64.0.5")
    #expect(size.height == 1600)
  }

  @Test func resolverIgnoresStaleOrDifferentHostsPreset() {
    var otherHost = HostProfile(displayName: "Other", host: "other.local", username: "bud")
    otherHost.notDeskPortraitPreset = .tall
    let size = NotDeskPortraitPreset.notDeskRequestSize(for: otherHost, connectingHost: "potna.local")
    #expect(size.height == NotDeskPortraitPreset.defaultPreset.height)
  }

  @Test func resolverFallsBackToDefaultWhenNoProfile() {
    let size = NotDeskPortraitPreset.notDeskRequestSize(for: nil, connectingHost: "potna.local")
    #expect(size.height == NotDeskPortraitPreset.defaultPreset.height)
  }
}
