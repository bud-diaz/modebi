import UIKit

/// Seam over UIApplication's background-task API, purely so the
/// exactly-once bookkeeping below is unit-testable with a fake.
protocol BackgroundTaskProviding {
  func beginBackgroundTask(withName name: String?, expirationHandler handler: (@MainActor @Sendable () -> Void)?) -> UIBackgroundTaskIdentifier
  func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier)
}

extension UIApplication: BackgroundTaskProviding {}

/// Guarantees the OS gives the process time to run one unit of background
/// work -- here, `ConnectionCoordinator.handleScenePhase(.background)` --
/// before suspending it. Without this, the `Task` spawned from
/// `RootView`'s `.onChange(of: scenePhase)` has no guaranteed execution
/// time at all once the scene backgrounds, which is the root cause this
/// type exists to close (see the 2026-10-16 background-reconnect
/// regression in `docs/host-compatibility-matrix.md`).
///
/// `endBackgroundTask` must be called exactly once no matter which path
/// fires first: the work finishing normally, or the OS-driven expiration
/// handler. Both paths here call it synchronously, never via `Task`/
/// `await` -- doing so asynchronously would reintroduce the exact
/// scheduling gap this type is meant to close.
/// All mutable state is protected by `lock`; safe to call `begin`/`end`
/// from any thread, including the main-actor expiration handler.
final class BackgroundDisconnectAssertion: @unchecked Sendable {
  private let provider: any BackgroundTaskProviding
  private let lock = NSLock()
  private var taskID: UIBackgroundTaskIdentifier = .invalid
  private var hasEnded = false

  init(provider: any BackgroundTaskProviding) {
    self.provider = provider
  }

  func begin(name: String) {
    let id = provider.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    lock.lock()
    if hasEnded {
      // Expiration fired before this line could store the id.
      lock.unlock()
      provider.endBackgroundTask(id)
      return
    }
    taskID = id
    lock.unlock()
  }

  func end() {
    lock.lock()
    guard !hasEnded else {
      lock.unlock()
      return
    }
    hasEnded = true
    let id = taskID
    taskID = .invalid
    lock.unlock()
    guard id != .invalid else { return }
    provider.endBackgroundTask(id)
  }
}
