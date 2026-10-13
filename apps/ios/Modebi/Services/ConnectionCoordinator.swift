import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
final class ConnectionCoordinator {
  @ObservationIgnored private let client: RDPClient
  private var lastProfile: RDPConnectionProfile?
  private var lastPassword: String?
  private(set) var userWantsConnection = false
  private(set) var state: RDPConnectionState = .disconnected

  init(client: RDPClient) {
    self.client = client
  }

  func connect(_ profile: RDPConnectionProfile, password: String) async {
    userWantsConnection = true
    lastProfile = profile
    lastPassword = password
    state = .connecting

    do {
      try await client.connect(profile, password: password)
      state = client.state
    } catch {
      state = .failed(message: error.localizedDescription)
    }
  }

  func handleScenePhase(_ phase: ScenePhase) async {
    switch phase {
    case .active:
      await reconnectIfNeeded()
    case .background:
      await suspendForBackground()
    case .inactive:
      break
    @unknown default:
      break
    }
  }

  func forceDisconnect() async {
    userWantsConnection = false
    lastPassword = nil
    await client.disconnect()
    state = .disconnected
  }

  private func reconnectIfNeeded() async {
    guard userWantsConnection else { return }
    guard case .connected = state else {
      await reconnect()
      return
    }
  }

  private func reconnect() async {
    guard let lastProfile, let lastPassword else { return }
    state = .reconnecting

    do {
      try await client.connect(lastProfile, password: lastPassword)
      state = client.state
    } catch {
      state = .failed(message: error.localizedDescription)
    }
  }

  private func suspendForBackground() async {
    guard userWantsConnection else { return }
    await client.disconnect()
    state = .reconnecting
  }
}
