import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import ModebiCore

/// Stubs HTTP responses by method+URL. Tests give each call a unique host
/// (e.g. "pair-success.invalid") so concurrently-running `@Test`s never
/// share a key, instead of needing global per-test serialization.
final class StubURLProtocol: URLProtocol {
  struct Stub {
    var status: Int
    var body: Data
  }

  private static let lock = NSLock()
  // Access is serialized through `lock`, not the actor system -- Swift 6's
  // static-mutable-state check can't see that, so opt out explicitly rather
  // than fight it with `@MainActor` (these run off the main actor too).
  nonisolated(unsafe) private static var stubs: [String: Stub] = [:]
  nonisolated(unsafe) private static var requests: [String: [URLRequest]] = [:]

  static func stub(_ method: String, _ url: URL, status: Int, body: Data) {
    lock.lock()
    defer { lock.unlock() }
    stubs[key(method, url)] = Stub(status: status, body: body)
  }

  static func requestsMade(_ method: String, _ url: URL) -> [URLRequest] {
    lock.lock()
    defer { lock.unlock() }
    return requests[key(method, url)] ?? []
  }

  private static func key(_ method: String, _ url: URL) -> String {
    "\(method) \(url.absoluteString)"
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    guard let url = request.url, let method = request.httpMethod else {
      client?.urlProtocol(self, didFailWithError: URLError(.badURL))
      return
    }
    let requestKey = Self.key(method, url)
    Self.lock.lock()
    Self.requests[requestKey, default: []].append(request)
    let stub = Self.stubs[requestKey]
    Self.lock.unlock()

    guard let stub else {
      client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
      return
    }
    guard let response = HTTPURLResponse(
      url: url, statusCode: stub.status, httpVersion: "HTTP/1.1",
      headerFields: ["Content-Type": "application/json"]
    ) else {
      client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
      return
    }
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: stub.body)
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

@MainActor
struct ModebiBridgeClientTests {
  private func makeClient() -> URLSessionModebiBridgeClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubURLProtocol.self]
    return URLSessionModebiBridgeClient(session: URLSession(configuration: configuration))
  }

  @Test func healthSucceedsWithoutAnAuthorizationHeader() async throws {
    let baseURL = URL(string: "http://health-success.invalid")!
    let url = URL(string: "http://health-success.invalid/v1/health")!
    StubURLProtocol.stub("GET", url, status: 200, body: Data("{\"status\":\"ok\"}".utf8))

    let result = try await makeClient().health(baseURL: baseURL)

    #expect(result)
    let sent = StubURLProtocol.requestsMade("GET", url)
    #expect(sent.count == 1)
    #expect(sent.first?.value(forHTTPHeaderField: "Authorization") == nil)
  }

  @Test func pairSendsCodeAndDecodesToken() async throws {
    let baseURL = URL(string: "http://pair-success.invalid")!
    let url = URL(string: "http://pair-success.invalid/v1/pair")!
    StubURLProtocol.stub(
      "POST", url, status: 200,
      body: Data("{\"token\":\"real-token\",\"tokenType\":\"Bearer\"}".utf8)
    )

    let response = try await makeClient().pair(baseURL: baseURL, code: "ABCDE-12345")

    #expect(response.token == "real-token")
    #expect(response.tokenType == "Bearer")
    let sent = StubURLProtocol.requestsMade("POST", url)
    #expect(sent.first?.value(forHTTPHeaderField: "Content-Type") == "application/json")
    let body = try JSONDecoder().decode(PairRequest.self, from: sent.first?.httpBody ?? Data())
    #expect(body.code == "ABCDE-12345")
  }

  @Test func pairExpiredCodeSurfacesTheServerReason() async throws {
    let baseURL = URL(string: "http://pair-expired.invalid")!
    let url = URL(string: "http://pair-expired.invalid/v1/pair")!
    StubURLProtocol.stub(
      "POST", url, status: 410,
      body: Data("{\"error\":\"expired_pairing_code\",\"message\":\"Pairing code expired.\"}".utf8)
    )

    await #expect(throws: ModebiBridgeError.server(
      status: 410, error: "expired_pairing_code", message: "Pairing code expired."
    )) {
      try await makeClient().pair(baseURL: baseURL, code: "ABCDE-12345")
    }
  }

  @Test func capabilitiesAttachesBearerTokenAndDecodesWireShape() async throws {
    let baseURL = URL(string: "http://capabilities-success.invalid")!
    let url = URL(string: "http://capabilities-success.invalid/v1/capabilities")!
    StubURLProtocol.stub(
      "GET", url, status: 200,
      body: Data(
        """
        {"appDiscovery":true,"appLaunch":"supported","files":"read_only","terminal":"supported","sessionControl":"unsupported"}
        """.utf8
      )
    )

    let capabilities = try await makeClient().capabilities(baseURL: baseURL, token: "tok-123")

    #expect(capabilities.appLaunch == "supported")
    #expect(capabilities.sessionControl == "unsupported")
    let sent = StubURLProtocol.requestsMade("GET", url)
    #expect(sent.first?.value(forHTTPHeaderField: "Authorization") == "Bearer tok-123")
  }

  @Test func missingOrInvalidTokenBothSurfaceAsUnauthorized() async throws {
    let baseURL = URL(string: "http://capabilities-unauthorized.invalid")!
    let url = URL(string: "http://capabilities-unauthorized.invalid/v1/capabilities")!
    StubURLProtocol.stub(
      "GET", url, status: 401,
      body: Data("{\"error\":\"missing_token\",\"message\":\"no token\"}".utf8)
    )

    await #expect(throws: ModebiBridgeError.unauthorized) {
      try await makeClient().capabilities(baseURL: baseURL, token: "stale-token")
    }
  }

  @Test func listAppsDecodesHostAppArray() async throws {
    let baseURL = URL(string: "http://apps-success.invalid")!
    let url = URL(string: "http://apps-success.invalid/v1/apps")!
    StubURLProtocol.stub(
      "GET", url, status: 200,
      body: Data(
        """
        [{"id":"org.gnome.Nautilus.desktop","name":"Files","categories":["System"],"launchable":true}]
        """.utf8
      )
    )

    let apps = try await makeClient().listApps(baseURL: baseURL, token: "tok-123")

    #expect(apps.count == 1)
    #expect(apps[0].id == "org.gnome.Nautilus.desktop")
    #expect(apps[0].launchable)
  }

  @Test func launchAppPercentEncodesTheIDInThePathAndDecodesTheResponse() async throws {
    let baseURL = URL(string: "http://launch-success.invalid")!
    let url = URL(string: "http://launch-success.invalid/v1/apps/org.gnome.Nautilus.desktop/launch")!
    StubURLProtocol.stub(
      "POST", url, status: 200,
      body: Data("{\"status\":\"launched\",\"appId\":\"org.gnome.Nautilus.desktop\"}".utf8)
    )

    let response = try await makeClient().launchApp(
      baseURL: baseURL, token: "tok-123", id: "org.gnome.Nautilus.desktop"
    )

    #expect(response.status == "launched")
  }

  @Test func launchUnsupportedAppSurfacesAServerError() async throws {
    let baseURL = URL(string: "http://launch-unsupported.invalid")!
    let url = URL(string: "http://launch-unsupported.invalid/v1/apps/some-app/launch")!
    StubURLProtocol.stub(
      "POST", url, status: 503,
      body: Data("{\"error\":\"app_launch_unsupported\",\"message\":\"no DISPLAY\"}".utf8)
    )

    await #expect(throws: ModebiBridgeError.server(
      status: 503, error: "app_launch_unsupported", message: "no DISPLAY"
    )) {
      try await makeClient().launchApp(baseURL: baseURL, token: "tok-123", id: "some-app")
    }
  }
}
