import Foundation
import Testing
@testable import GnomadUI

@MainActor private final class FakeAuthentication: GnomadAuthenticating {
  var available = true
  var result = true
  var calls: [GnomadAuthenticationReason] = []
  var biometry: GnomadBiometry = .faceID
  func authenticate(reason: GnomadAuthenticationReason) async -> Bool {
    calls.append(reason)
    return result
  }
}

@Suite(.serialized) @MainActor struct GnomadPrivacyTests {
  @Test func maskedEndpointNeverEchoesHost() {
    for host in ["192.0.2.10", "2001:db8::10", "example.invalid", "", " [bad]:host "] {
      let endpoint = GnomadEndpointPresentation(host: host, port: 3390)
      #expect(endpoint.masked == "••••••••:3390")
      #expect(!endpoint.masked.contains(host.isEmpty ? "impossible" : host))
      #expect(endpoint.accessibilityValue(revealed: false) == endpoint.masked)
    }
    #expect(GnomadEndpointPresentation(host: "192.0.2.10", port: 3389).masked == "••••••••:3389")
  }

  @Test func revealRequiresAuthenticationAndExpires() async {
    let fake = FakeAuthentication()
    let clock = MutableClock()
    let privacy = GnomadPrivacyController(authenticator: fake, defaults: UserDefaults(suiteName: UUID().uuidString)!, now: { clock.date })
    privacy.sceneDidChange(isActive: true, isBackground: false)
    let id = UUID()
    fake.result = false
    #expect(await privacy.revealEndpoint(id) == false)
    #expect(!privacy.isEndpointRevealed(id))
    fake.result = true
    #expect(await privacy.revealEndpoint(id))
    #expect(privacy.isEndpointRevealed(id))
    clock.date = clock.date.addingTimeInterval(16)
    #expect(!privacy.isEndpointRevealed(id))
    #expect(fake.calls == [.endpointReveal, .endpointReveal])
  }

  @Test func detailsDeniedBeforePresentationAndGraceAllowsSecondAction() async {
    let fake = FakeAuthentication()
    let clock = MutableClock()
    let privacy = GnomadPrivacyController(authenticator: fake, defaults: UserDefaults(suiteName: UUID().uuidString)!, now: { clock.date })
    privacy.sceneDidChange(isActive: true, isBackground: false)
    fake.result = false
    #expect(await privacy.authorize(.machineDetails) == false)
    fake.result = true
    #expect(await privacy.authorize(.machineDetails))
    #expect(await privacy.revealEndpoint(UUID()))
    #expect(fake.calls == [.machineDetails, .machineDetails])
    clock.date = clock.date.addingTimeInterval(61)
    #expect(await privacy.authorize(.machineDetails))
    #expect(fake.calls.count == 3)
  }

  @Test func preferenceRequiresAuthenticationBothWaysAndRestores() async {
    let fake = FakeAuthentication()
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    let privacy = GnomadPrivacyController(authenticator: fake, defaults: defaults)
    privacy.sceneDidChange(isActive: true, isBackground: false)
    fake.result = false
    #expect(await privacy.setAppLockEnabled(true) == false)
    #expect(!privacy.appLockEnabled)
    fake.result = true
    #expect(await privacy.setAppLockEnabled(true))
    #expect(GnomadPrivacyController(authenticator: fake, defaults: defaults).appLockEnabled)
    fake.result = false
    #expect(await privacy.setAppLockEnabled(false) == false)
    #expect(privacy.appLockEnabled)
    fake.result = true
    #expect(await privacy.setAppLockEnabled(false))
    #expect(!GnomadPrivacyController(authenticator: fake, defaults: defaults).appLockEnabled)
  }

  @Test func coldLaunchAndBackgroundLockDoNotTreatInactiveAsNewLock() async {
    let fake = FakeAuthentication()
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    defaults.set(true, forKey: "gnomad.requireDeviceAuthentication")
    let privacy = GnomadPrivacyController(authenticator: fake, defaults: defaults)
    #expect(privacy.isShieldVisible && privacy.isLocked)
    privacy.sceneDidChange(isActive: true, isBackground: false)
    #expect(privacy.isLocked)
    fake.result = false
    #expect(await privacy.unlock() == false)
    #expect(privacy.isShieldVisible)
    fake.result = true
    #expect(await privacy.unlock())
    privacy.sceneDidChange(isActive: false, isBackground: false)
    #expect(privacy.isShieldVisible && !privacy.isLocked)
    privacy.sceneDidChange(isActive: true, isBackground: false)
    #expect(!privacy.isShieldVisible)
    privacy.sceneDidChange(isActive: false, isBackground: true)
    privacy.sceneDidChange(isActive: true, isBackground: false)
    #expect(privacy.isLocked && privacy.isShieldVisible)
    #expect(fake.calls == [.appUnlock, .appUnlock])
  }

  @Test func unavailablePreferenceDoesNotEnableAndBackgroundInvalidatesGrace() async {
    let fake = FakeAuthentication()
    fake.available = false
    let privacy = GnomadPrivacyController(authenticator: fake, defaults: UserDefaults(suiteName: UUID().uuidString)!)
    privacy.sceneDidChange(isActive: true, isBackground: false)
    #expect(await privacy.setAppLockEnabled(true) == false)
    #expect(!privacy.appLockEnabled)
    fake.available = true
    let id = UUID()
    #expect(await privacy.revealEndpoint(id))
    privacy.sceneDidChange(isActive: false, isBackground: true)
    #expect(!privacy.isEndpointRevealed(id))
    privacy.sceneDidChange(isActive: true, isBackground: false)
    #expect(await privacy.revealEndpoint(id))
    #expect(fake.calls.count == 2)
  }
}

@MainActor private final class MutableClock {
  var date = Date(timeIntervalSince1970: 1_000_000)
}
