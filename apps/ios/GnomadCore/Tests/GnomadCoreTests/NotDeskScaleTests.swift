import Foundation
import Testing
@testable import GnomadCore

struct NotDeskScaleTests {
  @Test func allScalesMapToDocumentedPercentages() {
    #expect(NotDeskScale.compact.percent == 150)
    #expect(NotDeskScale.balanced.percent == 225)
    #expect(NotDeskScale.touch.percent == 300)
  }

  @Test func defaultScaleIsTouch() {
    #expect(NotDeskScale.defaultScale == .touch)
  }

  @Test func legacyHostProfileWithoutScaleKeyStillDecodes() throws {
    let legacyJSON = """
    {"id":"\(UUID().uuidString)","displayName":"Potna","host":"potna.local","rdpPort":3389,"username":"bud","security":0}
    """.data(using: .utf8)!
    let restored = try JSONDecoder().decode(HostProfile.self, from: legacyJSON)
    #expect(restored.notDeskScale == nil)
    #expect((restored.notDeskScale ?? .defaultScale) == .touch)
  }

  @Test func savedScaleChoiceSurvivesJSONRoundTrip() throws {
    var host = HostProfile(displayName: "Potna", host: "potna.local", username: "bud")
    host.notDeskScale = .compact
    let restored = try JSONDecoder().decode(HostProfile.self, from: JSONEncoder().encode(host))
    #expect(restored.notDeskScale == .compact)
  }

  @Test func fineTuneRangesSpanOneHundredPointsFromEachPresetsBase() {
    #expect(NotDeskScale.compact.fineTuneRange == 150...250)
    #expect(NotDeskScale.balanced.fineTuneRange == 225...325)
    #expect(NotDeskScale.touch.fineTuneRange == 300...400)
  }

  @Test func legacyHostProfileWithoutFineTuneKeyStillDecodes() throws {
    let legacyJSON = """
    {"id":"\(UUID().uuidString)","displayName":"Potna","host":"potna.local","rdpPort":3389,"username":"bud","security":0}
    """.data(using: .utf8)!
    let restored = try JSONDecoder().decode(HostProfile.self, from: legacyJSON)
    #expect(restored.notDeskScaleFineTunePercent == nil)
  }

  @Test func savedFineTuneChoiceSurvivesJSONRoundTrip() throws {
    var host = HostProfile(displayName: "Potna", host: "potna.local", username: "bud")
    host.notDeskScale = .compact
    host.notDeskScaleFineTunePercent = 210
    let restored = try JSONDecoder().decode(HostProfile.self, from: JSONEncoder().encode(host))
    #expect(restored.notDeskScaleFineTunePercent == 210)
  }
}
