import Foundation
import Testing
@testable import ModebiCore

@MainActor
struct CompanionCoordinatorTests {
  private let profile = HostProfile(displayName: "Ubuntu", host: "potna.local", username: "bud")

  private func makeCoordinator(client: FakeModebiBridgeClient = FakeModebiBridgeClient()) -> CompanionCoordinator {
    CompanionCoordinator(client: client, tokenStore: CompanionTokenStore(access: FakeKeychainAccess()))
  }

  @Test func pairSuccessStoresTokenAndRefreshesApps() async {
    let client = FakeModebiBridgeClient()
    client.listAppsResult = .success([HostApp(id: "org.gnome.Nautilus.desktop", name: "Files")])
    let coordinator = makeCoordinator(client: client)

    await coordinator.pair(code: "ABCDE-12345", host: profile)

    #expect(coordinator.isPaired)
    #expect(coordinator.hostApps.map(\.id) == ["org.gnome.Nautilus.desktop"])
    #expect(client.pairedCodes == ["ABCDE-12345"])
    #expect(coordinator.lastError == nil)
  }

  @Test func pairFailureLeavesCoordinatorUnpairedWithTheServerReason() async {
    let client = FakeModebiBridgeClient()
    client.pairResult = .failure(ModebiBridgeError.server(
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
    let coordinator = CompanionCoordinator(client: FakeModebiBridgeClient(), tokenStore: tokenStore)

    coordinator.restoreSavedPairing(for: profile)

    #expect(coordinator.isPaired)
  }

  @Test func restoreSavedPairingWithNoTokenStaysUnpaired() {
    let coordinator = makeCoordinator()

    coordinator.restoreSavedPairing(for: profile)

    #expect(!coordinator.isPaired)
  }

  @Test func launchAppWithoutPairingFailsWithoutCallingTheClient() async {
    let client = FakeModebiBridgeClient()
    let coordinator = makeCoordinator(client: client)

    let launched = await coordinator.launchApp(HostApp(id: "org.gnome.Nautilus.desktop", name: "Files"), host: profile)

    #expect(!launched)
    #expect(client.launchedAppIDs.isEmpty)
  }

  @Test func launchAppAfterPairingCallsTheClientWithTheStoredToken() async {
    let client = FakeModebiBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: profile)

    let launched = await coordinator.launchApp(HostApp(id: "org.gnome.Nautilus.desktop", name: "Files"), host: profile)

    #expect(launched)
    #expect(client.launchedAppIDs == ["org.gnome.Nautilus.desktop"])
    #expect(client.capturedTokens.allSatisfy { $0 == "fake-token" })
  }

  @Test func launchFailureIsSurfacedButDoesNotClearPairing() async {
    let client = FakeModebiBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    client.launchAppResult = .failure(ModebiBridgeError.server(
      status: 503, error: "app_launch_unsupported", message: "no DISPLAY"
    ))

    let launched = await coordinator.launchApp(HostApp(id: "org.gnome.Nautilus.desktop", name: "Files"), host: profile)

    #expect(!launched)
    #expect(coordinator.isPaired)
    #expect(coordinator.lastError == .server(status: 503, error: "app_launch_unsupported", message: "no DISPLAY"))
  }

  /// modebid keeps only one active token (docs/security.md); a pairing
  /// from elsewhere silently invalidates this device's. The coordinator
  /// should self-heal back to unpaired rather than staying stuck "paired"
  /// but permanently failing with no way back into PairHostView.
  @Test func unauthorizedLaunchFailureClearsPairing() async {
    let client = FakeModebiBridgeClient()
    let tokenStore = CompanionTokenStore(access: FakeKeychainAccess())
    let coordinator = CompanionCoordinator(client: client, tokenStore: tokenStore)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    client.launchAppResult = .failure(ModebiBridgeError.unauthorized)

    let launched = await coordinator.launchApp(HostApp(id: "org.gnome.Nautilus.desktop", name: "Files"), host: profile)

    #expect(!launched)
    #expect(!coordinator.isPaired)
    #expect(coordinator.lastError == .unauthorized)
    #expect(throws: CompanionTokenStoreError.missingToken) {
      try tokenStore.readToken(for: profile.id)
    }
  }

  @Test func unauthorizedRefreshAppsFailureClearsPairing() async {
    let client = FakeModebiBridgeClient()
    let coordinator = makeCoordinator(client: client)
    await coordinator.pair(code: "ABCDE-12345", host: profile)
    client.capabilitiesResult = .failure(ModebiBridgeError.unauthorized)

    await coordinator.refreshApps(for: profile)

    #expect(!coordinator.isPaired)
    #expect(coordinator.lastError == .unauthorized)
  }

  @Test func unpairClearsStoredTokenAndDiscoveredState() async {
    let client = FakeModebiBridgeClient()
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
}
