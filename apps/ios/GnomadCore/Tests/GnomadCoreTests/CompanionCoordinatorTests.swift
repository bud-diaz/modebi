import Foundation
import Testing
@testable import GnomadCore

@MainActor
struct CompanionCoordinatorTests {
  private let profile = HostProfile(displayName: "Ubuntu", host: "potna.local", username: "bud")

  private func makeCoordinator(client: FakeGnomadBridgeClient = FakeGnomadBridgeClient()) -> CompanionCoordinator {
    CompanionCoordinator(client: client, tokenStore: CompanionTokenStore(access: FakeKeychainAccess()))
  }

  @Test func pairSuccessStoresTokenAndRefreshesApps() async {
    let client = FakeGnomadBridgeClient()
    client.listAppsResult = .success([HostApp(id: "org.gnome.Nautilus.desktop", name: "Files")])
    let coordinator = makeCoordinator(client: client)

    await coordinator.pair(code: "ABCDE-12345", host: profile)

    #expect(coordinator.isPaired)
    #expect(coordinator.hostApps.map(\.id) == ["org.gnome.Nautilus.desktop"])
    #expect(client.pairedCodes == ["ABCDE-12345"])
    #expect(coordinator.lastError == nil)
  }

  @Test func windowsPairingStoresCredentialsPinAndUpdatesTheSavedProfile() async throws {
    let client = FakeGnomadBridgeClient()
    client.pairResult = .success(PairResponse(
      token: "windows-token", tokenType: "Bearer",
      desktopServer: PairDesktopServerResponse(
        port: 3390, username: "gnomad-device", password: "rdp-secret", certFingerprint: "AA:BB"
      )
    ))
    let keychain = FakeKeychainAccess()
    let tokenStore = CompanionTokenStore(access: keychain)
    let credentials = KeychainCredentialStore(access: keychain)
    let pins = CompanionCertificatePinStore(access: keychain)
    let suite = "CompanionCoordinatorTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    let store = HostProfileStore(defaults: defaults)
    try store.save(.init(profiles: [profile], activeProfileID: profile.id))
    let coordinator = CompanionCoordinator(
      client: client, tokenStore: tokenStore, credentialStore: credentials,
      profileStore: store, pinStore: pins
    )

    await coordinator.pair(code: "ABCDE-12345", host: profile)

    let saved = try #require(store.load().profiles.first)
    #expect(saved.hostPlatform == .windows)
    #expect(saved.rdpPort == 3390)
    #expect(saved.username == "gnomad-device")
    #expect(saved.security == .nla)
    #expect(try credentials.readPassword(for: profile.id) == "rdp-secret")
    #expect(try pins.readFingerprint(for: profile.id) == "AA:BB")
    defaults.removePersistentDomain(forName: suite)
  }

  @Test func pairFailureLeavesCoordinatorUnpairedWithTheServerReason() async {
    let client = FakeGnomadBridgeClient()
    client.pairResult = .failure(GnomadBridgeError.server(
      status: 410, error: "expired_pairing_code", message: "Pairing code expired."
    ))
    let coordinator = makeCoordinator(client: client)

    await coordinator.pair(code: "STALE-CODE1", host: profile)

    #expect(!coordinator.isPaired)
    #expect(coordinator.lastError == .server(status: 410, error: "expired_pairing_code", message: "Pairing code expired."))
  }

  @Test func restoreSavedPairingReflectsAPreviouslyStoredToken() throws {
    let tokenStore = CompanionTokenStore(access: FakeKeychainAccess())
    try tokenStore.saveToken("saved-token", for: profile.id)
    let coordinator = CompanionCoordinator(client: FakeGnomadBridgeClient(), tokenStore: tokenStore)

    coordinator.restoreSavedPairing(for: profile)

    #expect(coordinator.isPaired)
  }

  @Test func restoreSavedPairingWithNoTokenStaysUnpaired() {
    let coordinator = makeCoordinator()

    coordinator.restoreSavedPairing(for: profile)

    #expect(!coordinator.isPaired)
  }

  @Test func launchAppWithoutPairingFailsWithoutCallingTheClient() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)

    let launched = await coordinator.launchApp(HostApp(id: "org.gnome.Nautilus.desktop", name: "Files"), host: profile)

    #expect(!launched)
    #expect(client.launchedAppIDs.isEmpty)
  }

  @Test func launchAppAfterPairingCallsTheClientWithTheStoredToken() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: profile)

    let launched = await coordinator.launchApp(HostApp(id: "org.gnome.Nautilus.desktop", name: "Files"), host: profile)

    #expect(launched)
    #expect(client.launchedAppIDs == ["org.gnome.Nautilus.desktop"])
    #expect(client.capturedTokens.allSatisfy { $0 == "fake-token" })
  }

  @Test func launchFailureIsSurfacedButDoesNotClearPairing() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    client.launchAppResult = .failure(GnomadBridgeError.server(
      status: 503, error: "app_launch_unsupported", message: "no DISPLAY"
    ))

    let launched = await coordinator.launchApp(HostApp(id: "org.gnome.Nautilus.desktop", name: "Files"), host: profile)

    #expect(!launched)
    #expect(coordinator.isPaired)
    #expect(coordinator.lastError == .server(status: 503, error: "app_launch_unsupported", message: "no DISPLAY"))
  }

  /// gnomadd keeps only one active token (docs/security.md); a pairing
  /// from elsewhere silently invalidates this device's. The coordinator
  /// should self-heal back to unpaired rather than staying stuck "paired"
  /// but permanently failing with no way back into PairHostView.
  @Test func unauthorizedLaunchFailureClearsPairing() async {
    let client = FakeGnomadBridgeClient()
    let tokenStore = CompanionTokenStore(access: FakeKeychainAccess())
    let coordinator = CompanionCoordinator(client: client, tokenStore: tokenStore)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    client.launchAppResult = .failure(GnomadBridgeError.unauthorized)

    let launched = await coordinator.launchApp(HostApp(id: "org.gnome.Nautilus.desktop", name: "Files"), host: profile)

    #expect(!launched)
    #expect(!coordinator.isPaired)
    #expect(coordinator.lastError == .unauthorized)
    #expect(throws: CompanionTokenStoreError.missingToken) {
      try tokenStore.readToken(for: profile.id)
    }
  }

  @Test func unauthorizedRefreshAppsFailureClearsPairing() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    client.capabilitiesResult = .failure(GnomadBridgeError.unauthorized)

    await coordinator.refreshApps(for: profile)

    #expect(!coordinator.isPaired)
    #expect(coordinator.lastError == .unauthorized)
  }

  @Test func olderProfileDecodesPhoneDisplayAsOff() throws {
    let data = Data(#"{"id":"00000000-0000-0000-0000-000000000001","displayName":"Ubuntu","host":"potna.local","rdpPort":3389,"username":"bud","security":0,"bridgePort":null,"preferredWidth":null,"preferredHeight":null}"#.utf8)
    let profile = try JSONDecoder().decode(HostProfile.self, from: data)
    #expect(profile.phoneDisplayEnabled != true)
  }

  @Test func phoneModeWaitsForModeToCatchUpBeforeConnecting() async {
    // `status` is only ever the same support/capability flag as
    // capabilities' displayMode ("supported"/"unsupported") -- the host
    // never reports a transient "restarting"/"ready" status, so readiness
    // has to come from `mode` alone.
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    client.capabilitiesResult = .success(CapabilitiesResponse(appDiscovery: true, appLaunch: "supported", files: "read_only", terminal: "supported", sessionControl: "unsupported", displayMode: "supported"))
    await coordinator.refreshApps(for: profile)
    client.displayModePollResults = [DisplayModeResponse(status: "supported", mode: .mirror), DisplayModeResponse(status: "supported", mode: .phone)]
    let ready = await coordinator.prepareDisplay(for: profile, phone: true, attempts: 3, delay: { _ in })
    #expect(ready)
    #expect(client.requestedDisplayModes == [.phone])
    #expect(client.displayModePollCount == 2)
    await coordinator.endDisplay(for: profile)
    #expect(client.requestedDisplayModes == [.phone, .mirror])
  }

  @Test func unsupportedPhoneModeFallsBackWithoutPosting() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    let ready = await coordinator.prepareDisplay(for: profile, phone: true, attempts: 2, delay: { _ in })
    #expect(!ready)
    #expect(client.requestedDisplayModes.isEmpty)
  }

  @Test func timedOutRestartFallsBackToMirror() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    client.capabilitiesResult = .success(CapabilitiesResponse(appDiscovery: true, appLaunch: "supported", files: "read_only", terminal: "supported", sessionControl: "unsupported", displayMode: "supported"))
    await coordinator.refreshApps(for: profile)
    // `mode` never catches up to `.phone` across every poll attempt.
    client.displayModeResult = .success(DisplayModeResponse(status: "supported", mode: .mirror))
    let ready = await coordinator.prepareDisplay(for: profile, phone: true, attempts: 2, delay: { _ in })
    #expect(!ready)
    #expect(client.requestedDisplayModes == [.phone, .mirror])
    await coordinator.endDisplay(for: profile)
    #expect(client.requestedDisplayModes == [.phone, .mirror])
  }

  private let windowsProfile = HostProfile(
    displayName: "Gaming PC", host: "pc.local", hostPlatform: .windows, username: "gnomad-device"
  )

  @Test func windowsHostWithSupportedDesktopServerPostsOnePrimaryMirrorRequest() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: windowsProfile)
    client.capabilitiesResult = .success(CapabilitiesResponse(
      appDiscovery: true, appLaunch: "supported", files: "read_only", terminal: "supported",
      sessionControl: "unsupported", desktopServer: "supported", platform: .windows
    ))
    await coordinator.refreshApps(for: windowsProfile)
    client.desktopSessionResult = .success(DesktopSessionResponse(
      status: "ready", mode: .primaryMirror,
      sourceWidth: 2560, sourceHeight: 1440, streamWidth: 720, streamHeight: 1560,
      expiresAt: "2026-10-24T00:00:30Z"
    ))

    let result = await coordinator.prepareNotDesk(for: windowsProfile, requestedSize: (720, 1560))

    #expect(result == .windowsPrimaryMirror(sourceWidth: 2560, sourceHeight: 1440, streamWidth: 720, streamHeight: 1560))
    #expect(client.requestedDesktopSessions == [DesktopSessionRequest(mode: .primaryMirror, width: 720, height: 1560)])
  }

  @Test func linuxHostStillUsesDisplayModeThroughPrepareNotDesk() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    client.capabilitiesResult = .success(CapabilitiesResponse(appDiscovery: true, appLaunch: "supported", files: "read_only", terminal: "supported", sessionControl: "unsupported", displayMode: "supported"))
    await coordinator.refreshApps(for: profile)
    client.displayModePollResults = [DisplayModeResponse(status: "supported", mode: .phone)]

    let result = await coordinator.prepareNotDesk(for: profile, requestedSize: (720, 1560))

    #expect(result == .linuxPhoneDisplay)
    #expect(client.requestedDesktopSessions.isEmpty)
    #expect(client.requestedDisplayModes == [.phone])
  }

  @Test func olderProfileDecodesNotDeskMethodAsExtend() throws {
    let data = Data(#"{"id":"00000000-0000-0000-0000-000000000001","displayName":"Ubuntu","host":"potna.local","rdpPort":3389,"username":"bud","security":0,"phoneDisplayEnabled":true}"#.utf8)
    let profile = try JSONDecoder().decode(HostProfile.self, from: data)
    #expect(profile.notDeskMethod == nil)
    #expect((profile.notDeskMethod ?? .defaultMethod) == .extend)
    var rotated = profile
    rotated.notDeskMethod = .rotatePrimary
    let roundTrip = try JSONDecoder().decode(HostProfile.self, from: JSONEncoder().encode(rotated))
    #expect(roundTrip.notDeskMethod == .rotatePrimary)
  }

  @Test func capabilitiesDecodeDisplayRotateAndDefaultItForOlderHosts() throws {
    let old = Data(#"{"appDiscovery":true,"appLaunch":"supported","files":"read_only","terminal":"supported","sessionControl":"unsupported","displayMode":"supported"}"#.utf8)
    #expect(try JSONDecoder().decode(CapabilitiesResponse.self, from: old).displayRotate == "unsupported")
    let new = Data(#"{"appDiscovery":true,"appLaunch":"supported","files":"read_only","terminal":"supported","sessionControl":"unsupported","displayMode":"supported","displayRotate":"supported"}"#.utf8)
    #expect(try JSONDecoder().decode(CapabilitiesResponse.self, from: new).displayRotate == "supported")
    #expect(String(decoding: try JSONEncoder().encode(DisplayModeRequest(mode: .rotate)), as: UTF8.self) == #"{"mode":"rotate"}"#)
  }

  @Test func rotateMethodPostsRotateAndEndRestoresMirror() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    client.capabilitiesResult = .success(CapabilitiesResponse(
      appDiscovery: true, appLaunch: "supported", files: "read_only", terminal: "supported",
      sessionControl: "unsupported", displayMode: "supported", displayRotate: "supported"
    ))
    await coordinator.refreshApps(for: profile)
    client.displayModePollResults = [DisplayModeResponse(status: "supported", mode: .rotate)]

    let result = await coordinator.prepareNotDesk(for: profile, requestedSize: (720, 1560), method: .rotatePrimary)

    #expect(result == .linuxRotatedPrimary)
    #expect(client.requestedDisplayModes == [.rotate])
    await coordinator.endDisplay(for: profile)
    #expect(client.requestedDisplayModes == [.rotate, .mirror])
  }

  @Test func rotateMethodOnHostWithoutRotateFallsBackToNativeNotExtend() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    client.capabilitiesResult = .success(CapabilitiesResponse(appDiscovery: true, appLaunch: "supported", files: "read_only", terminal: "supported", sessionControl: "unsupported", displayMode: "supported"))
    await coordinator.refreshApps(for: profile)
    client.displayModeResult = .success(DisplayModeResponse(status: "supported", mode: .mirror))

    let result = await coordinator.prepareNotDesk(for: profile, requestedSize: (720, 1560), method: .rotatePrimary)

    #expect(result == .nativeFallback(message: CompanionCoordinator.rotateFallbackMessage))
    #expect(!client.requestedDisplayModes.contains(.rotate))
    #expect(!client.requestedDisplayModes.contains(.phone))
  }

  @Test func windowsHostWithoutDesktopServerSupportFallsBackToNativeWithoutPosting() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: windowsProfile)
    // Old/unsupported host: capabilities default desktopServer to "unsupported".

    let result = await coordinator.prepareNotDesk(for: windowsProfile, requestedSize: (720, 1560))

    #expect(result == .nativeFallback(message: CompanionCoordinator.nativeFallbackMessage))
    #expect(client.requestedDesktopSessions.isEmpty)
  }

  @Test func windowsPrimaryMirrorFailureFallsBackToNativeRatherThanFailingTheConnection() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: windowsProfile)
    client.capabilitiesResult = .success(CapabilitiesResponse(
      appDiscovery: true, appLaunch: "supported", files: "read_only", terminal: "supported",
      sessionControl: "unsupported", desktopServer: "supported", platform: .windows
    ))
    await coordinator.refreshApps(for: windowsProfile)
    client.desktopSessionResult = .failure(GnomadBridgeError.network("busy"))

    let result = await coordinator.prepareNotDesk(for: windowsProfile, requestedSize: (720, 1560))

    #expect(result == .nativeFallback(message: CompanionCoordinator.nativeFallbackMessage))
  }

  @Test func endDisplayAfterWindowsPrimaryMirrorOnlyClearsLocalStateWithoutPostingDisplayMode() async {
    let client = FakeGnomadBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: windowsProfile)
    client.capabilitiesResult = .success(CapabilitiesResponse(
      appDiscovery: true, appLaunch: "supported", files: "read_only", terminal: "supported",
      sessionControl: "unsupported", desktopServer: "supported", platform: .windows
    ))
    await coordinator.refreshApps(for: windowsProfile)
    _ = await coordinator.prepareNotDesk(for: windowsProfile, requestedSize: (720, 1560))

    await coordinator.endDisplay(for: windowsProfile)

    #expect(client.requestedDisplayModes.isEmpty, "Windows has no displayMode endpoint to call")
  }

  @Test func unpairClearsStoredTokenAndDiscoveredState() async {
    let client = FakeGnomadBridgeClient()
    client.listAppsResult = .success([HostApp(id: "org.gnome.Nautilus.desktop", name: "Files")])
    let tokenStore = CompanionTokenStore(access: FakeKeychainAccess())
    let coordinator = CompanionCoordinator(client: client, tokenStore: tokenStore)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    #expect(coordinator.isPaired)
    #expect(!coordinator.hostApps.isEmpty)

    coordinator.unpair(for: profile)

    #expect(!coordinator.isPaired)
    #expect(coordinator.hostApps.isEmpty)
    #expect(coordinator.capabilities == nil)
    #expect(throws: CompanionTokenStoreError.missingToken) {
      try tokenStore.readToken(for: profile.id)
    }
  }

  /// Deleting a saved-but-not-active profile must not disturb the shared
  /// isPaired/hostApps/capabilities state, which reflects the active one.
  @Test func forgetTokenDeletesOnlyThatProfilesTokenWithoutTouchingSharedState() async throws {
    let other = HostProfile(displayName: "Other", host: "other.local", username: "bud")
    let client = FakeGnomadBridgeClient()
    client.listAppsResult = .success([HostApp(id: "org.gnome.Nautilus.desktop", name: "Files")])
    let tokenStore = CompanionTokenStore(access: FakeKeychainAccess())
    try tokenStore.saveToken("other-token", for: other.id)
    let coordinator = CompanionCoordinator(client: client, tokenStore: tokenStore)
    await coordinator.pair(code: "ABCDE-12345", host: profile)

    coordinator.forgetToken(for: other)

    #expect(coordinator.isPaired)
    #expect(!coordinator.hostApps.isEmpty)
    #expect(throws: CompanionTokenStoreError.missingToken) {
      try tokenStore.readToken(for: other.id)
    }
  }
}
