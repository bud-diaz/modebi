import Testing
import UIKit
@testable import ModebiUI

/// Runs only via a real `xcodebuild test` (t640 or another Mac-available
/// environment) -- `ModebiUI` imports UIKit/SwiftUI, which has no module on
/// Linux, so this cannot execute from the Linux sandbox this change was
/// otherwise developed in. Written and reviewed, not yet run; do not treat
/// it as passing until it has actually executed somewhere.
final class FakeBackgroundTaskProvider: BackgroundTaskProviding, @unchecked Sendable {
  private(set) var beginCount = 0
  private(set) var endedIDs: [UIBackgroundTaskIdentifier] = []
  private var nextID = 1
  private var expirationHandler: (@MainActor @Sendable () -> Void)?

  func beginBackgroundTask(withName name: String?, expirationHandler handler: (@MainActor @Sendable () -> Void)?) -> UIBackgroundTaskIdentifier {
    beginCount += 1
    expirationHandler = handler
    let id = UIBackgroundTaskIdentifier(rawValue: nextID)
    nextID += 1
    return id
  }

  func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
    endedIDs.append(identifier)
  }

  @MainActor
  func fireExpiration() {
    expirationHandler?()
  }
}

@Test func normalCompletionEndsExactlyOnce() {
  let provider = FakeBackgroundTaskProvider()
  let assertion = BackgroundDisconnectAssertion(provider: provider)

  assertion.begin(name: "test")
  assertion.end()
  assertion.end()

  #expect(provider.beginCount == 1)
  #expect(provider.endedIDs.count == 1)
}

@Test @MainActor func expirationBeforeCompletionEndsExactlyOnce() {
  let provider = FakeBackgroundTaskProvider()
  let assertion = BackgroundDisconnectAssertion(provider: provider)

  assertion.begin(name: "test")
  provider.fireExpiration()
  assertion.end()

  #expect(provider.beginCount == 1)
  #expect(provider.endedIDs.count == 1)
}

@Test func independentAssertionsDoNotInterfere() {
  let provider = FakeBackgroundTaskProvider()
  let first = BackgroundDisconnectAssertion(provider: provider)
  let second = BackgroundDisconnectAssertion(provider: provider)

  first.begin(name: "first")
  second.begin(name: "second")
  first.end()
  second.end()

  #expect(provider.beginCount == 2)
  #expect(provider.endedIDs.count == 2)
  #expect(Set(provider.endedIDs).count == 2)
}
