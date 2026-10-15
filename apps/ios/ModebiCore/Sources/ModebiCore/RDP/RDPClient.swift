import Foundation

@MainActor
public protocol RDPClient: AnyObject {
  var state: RDPConnectionState { get }

  func connect(_ profile: RDPConnectionProfile, password: String) async throws
  func disconnect() async
  func toggleKeyboard() async
  func sendKeyboardShortcut(_ shortcut: RDPKeyboardShortcut) async
  func resize(width: Int, height: Int) async
}
