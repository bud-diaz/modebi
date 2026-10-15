import Foundation
import Observation

@Observable
@MainActor
public final class ConnectionCoordinator {
  @ObservationIgnored private let client: RDPClient
  private var lastProfile: RDPConnectionProfile?
  private var lastPassword: String?
  public private(set) var userWantsConnection = false
  public private(set) var state: RDPConnectionState = .disconnected

  public init(client: RDPClient) {
    self.client = client
    if let adapter = client as? FreeRDPAdapter {
      adapter.onStateChange = { [weak self] state in self?.state = state }
    }
  }

  public func connect(_ profile: RDPConnectionProfile, password: String) async {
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

  public func handleScenePhase(_ phase: AppLifecyclePhase) async {
    switch phase {
    case .active:
      await reconnectIfNeeded()
    case .background:
      await suspendForBackground()
    case .inactive:
      break
    }
  }

  public func toggleKeyboard() async {
    await client.toggleKeyboard()
  }

  public func forceDisconnect() async {
    userWantsConnection = false
    lastPassword = nil
    await client.disconnect()
    state = .disconnected
  }

  private func reconnectIfNeeded() async {
    guard userWantsConnection else { return }
    guard state != .connected && state != .connecting && state != .reconnecting else { return }
    await reconnect()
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
