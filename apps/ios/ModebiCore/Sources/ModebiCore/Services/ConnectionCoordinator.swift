import Foundation
import Observation

@Observable
@MainActor
public final class ConnectionCoordinator {
  public typealias ReconnectDelay = @Sendable (Int) async -> Void

  @ObservationIgnored private let client: RDPClient
  @ObservationIgnored private let maxReconnectAttempts: Int
  @ObservationIgnored private let reconnectDelay: ReconnectDelay
  /// True for clients (FreeRDPAdapter) whose real connect/fail outcome arrives later via
  /// `onStateChange`, not by `connect()` throwing -- `connect()` returning without error just
  /// means "the attempt was launched," not "it succeeded." Bookkeeping below must key off
  /// that callback for such clients, not off this method's own do/catch.
  @ObservationIgnored private let reportsOutcomeAsynchronously: Bool
  private var lastProfile: RDPConnectionProfile?
  private var lastPassword: String?
  private var reconnectAttempt = 0
  /// Set only while an automatic reconnect() attempt is outstanding, so a later async
  /// failure can be attributed to the retry budget -- a user-initiated connect() failing
  /// does not consume it.
  private var isReconnectAttemptInFlight = false
  public private(set) var userWantsConnection = false
  public private(set) var state: RDPConnectionState = .disconnected
  public private(set) var retryExhausted = false
  public private(set) var inputMode: RDPInputMode = .directTouch
  public private(set) var touchTransport: RDPTouchTransport = .negotiating

  public init(
    client: RDPClient,
    maxReconnectAttempts: Int = 3,
    reconnectDelay: @escaping ReconnectDelay = { attempt in
      try? await Task.sleep(for: .seconds(Double(min(16, 1 << attempt))))
    }
  ) {
    self.client = client
    self.maxReconnectAttempts = maxReconnectAttempts
    self.reconnectDelay = reconnectDelay
    if let adapter = client as? FreeRDPAdapter {
      reportsOutcomeAsynchronously = true
      adapter.onStateChange = { [weak self] state in
        guard let self else { return }
        self.state = state
        self.noteOutcome(state)
      }
      adapter.onTouchTransportChange = { [weak self] transport in
        self?.touchTransport = transport
      }
    } else {
      reportsOutcomeAsynchronously = false
    }
    inputMode = client.inputMode
    touchTransport = client.touchTransport
  }

  public func connect(_ profile: RDPConnectionProfile, password: String) async {
    guard state != .connecting else { return }
    userWantsConnection = true
    lastProfile = profile
    lastPassword = password
    reconnectAttempt = 0
    retryExhausted = false
    state = .connecting

    do {
      try await client.connect(profile, password: password)
      state = client.state
      if !reportsOutcomeAsynchronously { noteOutcome(state) }
    } catch {
      state = .failed(message: error.localizedDescription)
      if !reportsOutcomeAsynchronously { noteOutcome(state) }
    }
  }

  /// Centralizes retry-budget bookkeeping so it fires exactly once per real outcome,
  /// whether that outcome is observed synchronously (FakeRDPClient-style clients) or
  /// reported later via `onStateChange` (FreeRDPAdapter).
  private func noteOutcome(_ outcome: RDPConnectionState) {
    switch outcome {
    case .connected:
      reconnectAttempt = 0
      retryExhausted = false
      isReconnectAttemptInFlight = false
    case .failed, .disconnected:
      guard isReconnectAttemptInFlight else { return }
      isReconnectAttemptInFlight = false
      guard userWantsConnection else { return }
      reconnectAttempt += 1
      if reconnectAttempt >= maxReconnectAttempts {
        retryExhausted = true
      }
    case .connecting, .reconnecting:
      break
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

  public func sendKeyboardShortcut(_ shortcut: RDPKeyboardShortcut) async {
    await client.sendKeyboardShortcut(shortcut)
  }

  public func setInputMode(_ mode: RDPInputMode) async {
    await client.setInputMode(mode)
    inputMode = client.inputMode
  }

  /// User-visible manual retry after bounded auto-retry gives up.
  public func retryNow() async {
    reconnectAttempt = 0
    retryExhausted = false
    await reconnect()
  }

  public func forceDisconnect() async {
    userWantsConnection = false
    lastPassword = nil
    reconnectAttempt = 0
    retryExhausted = false
    isReconnectAttemptInFlight = false
    await client.disconnect()
    state = .disconnected
  }

  private func reconnectIfNeeded() async {
    guard userWantsConnection else { return }
    // .reconnecting is the "paused after background, will retry" display state, not an
    // in-flight marker -- only .connecting (set the instant an attempt actually starts)
    // guards against double-launching a second attempt while one is already pending.
    guard state != .connected && state != .connecting else { return }
    guard !retryExhausted else { return }
    await reconnect()
  }

  private func reconnect() async {
    guard state != .connecting else { return }
    guard let lastProfile, let lastPassword else { return }
    state = .connecting
    isReconnectAttemptInFlight = true
    if reconnectAttempt > 0 { await reconnectDelay(reconnectAttempt) }

    do {
      try await client.connect(lastProfile, password: lastPassword)
      state = client.state
      if !reportsOutcomeAsynchronously { noteOutcome(state) }
    } catch {
      state = .failed(message: error.localizedDescription)
      if !reportsOutcomeAsynchronously { noteOutcome(state) }
    }
  }

  private func suspendForBackground() async {
    guard userWantsConnection else { return }
    await client.disconnect()
    state = .reconnecting
  }
}
