import Foundation

@MainActor
public protocol RDPClient: AnyObject {
  var state: RDPConnectionState { get }
  /// The preferred mode for the next session, and the live mode for the current one.
  /// Defaults to `.directTouch`.
  var inputMode: RDPInputMode { get }
  /// What the active (or most recently active) session actually negotiated for
  /// direct-finger input. `.negotiating` before any session has connected.
  var touchTransport: RDPTouchTransport { get }

  func connect(_ profile: RDPConnectionProfile, password: String) async throws
  func disconnect() async
  func toggleKeyboard() async
  func sendKeyboardShortcut(_ shortcut: RDPKeyboardShortcut) async
  func resize(width: Int, height: Int) async
  /// Sets the preferred mode for the next `connect()` call, and -- if a session is
  /// already connected -- pushes the change live so the native overlay can act on it.
  func setInputMode(_ mode: RDPInputMode) async
  /// Pushed live by a poller watching `/v1/capabilities` while connected to
  /// a Windows host (see `GnomadAppState`'s secure-desktop poll loop) -- the
  /// bridge surfaces a truthful "waiting for the secure desktop to clear"
  /// notice instead of leaving a frozen/black Desktop tab unexplained.
  /// No-op on hosts that can never report this (Linux).
  func setSecureDesktopActive(_ active: Bool) async
}
