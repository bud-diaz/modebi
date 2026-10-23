import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Real `TerminalTransport` over `URLSessionWebSocketTask`.
///
/// Uses the `receive() async throws` form, not the completion-handler
/// overload -- confirmed by hand against a live `modebid` that the
/// completion-handler form doesn't even compile under Linux's
/// `FoundationNetworking` (this type otherwise only needs to *compile* on
/// Linux; actually running a `ws://`/`http://` WebSocket task there throws
/// `NSURLErrorUnsupportedURL` immediately regardless of scheme -- a real
/// gap in `swift-corelibs-foundation`, not a bug here. Apple's own
/// implementation on iOS is mature and unaffected).
@MainActor
public final class URLSessionTerminalTransport: TerminalTransport {
  public var onReceive: ((Data) -> Void)?
  public var onClose: ((Error?) -> Void)?

  private let urlSession: URLSession
  private var task: URLSessionWebSocketTask?

  public init(urlSession: URLSession = .shared) {
    self.urlSession = urlSession
  }

  public func connect(baseURL: URL, token: String, terminalSession: TerminalSession) async throws {
    let url = URL(string: terminalSession.streamPath, relativeTo: baseURL) ?? baseURL
    var request = URLRequest(url: url)
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    let task = urlSession.webSocketTask(with: request)
    self.task = task
    task.resume()
    listen(on: task)
  }

  public func send(_ data: Data) async throws {
    guard let task else {
      throw ModebiBridgeError.network("Terminal is not connected.")
    }
    try await task.send(.data(data))
  }

  public func disconnect() async {
    task?.cancel(with: .normalClosure, reason: nil)
    task = nil
  }

  private func listen(on task: URLSessionWebSocketTask) {
    Task { @MainActor [weak self] in
      guard let self else { return }
      do {
        let message = try await task.receive()
        switch message {
        case .data(let data):
          self.onReceive?(data)
        case .string(let text):
          self.onReceive?(Data(text.utf8))
        @unknown default:
          break
        }
        self.listen(on: task)
      } catch {
        self.onClose?(error)
      }
    }
  }
}
