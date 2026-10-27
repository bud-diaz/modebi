import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import GnomadCore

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
struct GnomadBridgeClientTests {
  private func makeClient() -> URLSessionGnomadBridgeClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubURLProtocol.self]
    return URLSessionGnomadBridgeClient(session: URLSession(configuration: configuration))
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

    await #expect(throws: GnomadBridgeError.server(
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

  @Test func desktopSessionModelsUseTheDocumentedWireShape() throws {
    let request = DesktopSessionRequest(mode: .primaryMirror, width: 720, height: 1560)
    let encoded = try JSONEncoder().encode(request)
    let json = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    #expect(json["mode"] as? String == "primary_mirror")
    #expect(json["width"] as? Int == 720)
    #expect(json["height"] as? Int == 1560)

    let response = try JSONDecoder().decode(
      DesktopSessionResponse.self,
      from: Data(#"{"status":"ready","mode":"primary_mirror","sourceWidth":1920,"sourceHeight":1080,"streamWidth":720,"streamHeight":1560,"expiresAt":"2026-10-24T12:34:56Z"}"#.utf8)
    )
    #expect(response.mode == .primaryMirror)
    #expect(response.sourceWidth == 1920)
    #expect(response.streamHeight == 1560)
    #expect(response.expiresAt == "2026-10-24T12:34:56Z")
  }

  @Test func fakeDesktopSessionCapturesRequestAndReturnsConfiguredResult() async throws {
    let fake = FakeGnomadBridgeClient()
    let expected = DesktopSessionResponse(
      status: "ready", mode: .primaryMirror,
      sourceWidth: 2560, sourceHeight: 1440,
      streamWidth: 720, streamHeight: 1560,
      expiresAt: "2026-10-24T12:34:56Z"
    )
    fake.desktopSessionResult = .success(expected)

    let response = try await fake.prepareDesktopSession(
      baseURL: URL(string: "http://fake.invalid")!, token: "fake-token", width: 720, height: 1560
    )

    #expect(response == expected)
    #expect(fake.capturedTokens == ["fake-token"])
    #expect(fake.requestedDesktopSessions == [
      DesktopSessionRequest(mode: .primaryMirror, width: 720, height: 1560)
    ])
  }

  @Test func prepareDesktopSessionSendsAuthenticatedPost() async throws {
    let baseURL = URL(string: "http://desktop-session.invalid")!
    let url = URL(string: "http://desktop-session.invalid/v1/desktop/session")!
    StubURLProtocol.stub(
      "POST", url, status: 200,
      body: Data(#"{"status":"ready","mode":"primary_mirror","sourceWidth":1920,"sourceHeight":1080,"streamWidth":720,"streamHeight":1560,"expiresAt":"2026-10-24T12:34:56Z"}"#.utf8)
    )

    let response = try await makeClient().prepareDesktopSession(
      baseURL: baseURL, token: "secret", width: 720, height: 1560
    )

    #expect(response.status == "ready")
    let request = try #require(StubURLProtocol.requestsMade("POST", url).first)
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
    #expect(try JSONDecoder().decode(DesktopSessionRequest.self, from: request.httpBody ?? Data()) == DesktopSessionRequest(mode: .primaryMirror, width: 720, height: 1560))
  }

  @Test func displayModeUsesAuthenticatedGetAndPost() async throws {
    let base = URL(string: "http://display-mode.invalid")!
    let url = URL(string: "http://display-mode.invalid/v1/display/mode")!
    StubURLProtocol.stub("GET", url, status: 200, body: Data(#"{"status":"ready","mode":"phone","reason":null}"#.utf8))
    StubURLProtocol.stub("POST", url, status: 200, body: Data(#"{"status":"restarting","mode":"phone"}"#.utf8))
    let client = makeClient()
    let posted = try await client.setDisplayMode(baseURL: base, token: "secret", mode: .phone)
    let fetched = try await client.displayMode(baseURL: base, token: "secret")
    #expect(posted.status == "restarting")
    #expect(fetched.mode == .phone)
    let request = try #require(StubURLProtocol.requestsMade("POST", url).first)
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
    #expect(try JSONDecoder().decode(DisplayModeRequest.self, from: request.httpBody ?? Data()).mode == .phone)
  }

  @Test func pairDecodesOptionalWindowsDesktopServerCredentials() throws {
    let json = Data(#"{"token":"t","tokenType":"Bearer","desktopServer":{"port":3390,"username":"device","password":"secret","certFingerprint":"AA:BB"}}"#.utf8)
    let response = try JSONDecoder().decode(PairResponse.self, from: json)
    #expect(response.desktopServer?.port == 3390)
    #expect(response.desktopServer?.username == "device")
    #expect(response.desktopServer?.certFingerprint == "AA:BB")
  }

  @Test func oldCapabilitiesDefaultPlatformAndDesktopServerToLinuxUnsupported() throws {
    let json = Data(#"{"appDiscovery":true,"appLaunch":"supported","files":"read_only","terminal":"supported","sessionControl":"unsupported"}"#.utf8)
    let capabilities = try JSONDecoder().decode(CapabilitiesResponse.self, from: json)
    #expect(capabilities.platform == .linux)
    #expect(capabilities.desktopServer == "unsupported")
  }

  @Test func capabilitiesDecodeWindowsHostFields() throws {
    let json = Data(#"{"platform":"windows","desktopServer":"supported","appDiscovery":true,"appLaunch":"supported","files":"read_only","terminal":"supported","sessionControl":"unsupported","displayMode":"unsupported"}"#.utf8)
    let capabilities = try JSONDecoder().decode(CapabilitiesResponse.self, from: json)
    #expect(capabilities.platform == .windows)
    #expect(capabilities.desktopServer == "supported")
  }

  @Test func oldCapabilitiesDefaultDisplayModeToUnsupported() throws {
    let json = Data(#"{"appDiscovery":true,"appLaunch":"supported","files":"read_only","terminal":"supported","sessionControl":"unsupported"}"#.utf8)
    let capabilities = try JSONDecoder().decode(CapabilitiesResponse.self, from: json)
    #expect(capabilities.displayMode == "unsupported")
  }

  @Test func oldCapabilitiesDefaultSecureDesktopActiveToFalse() throws {
    let json = Data(#"{"appDiscovery":true,"appLaunch":"supported","files":"read_only","terminal":"supported","sessionControl":"unsupported"}"#.utf8)
    let capabilities = try JSONDecoder().decode(CapabilitiesResponse.self, from: json)
    #expect(capabilities.secureDesktopActive == false)
  }

  @Test func capabilitiesDecodesSecureDesktopActiveWhenPresent() throws {
    let json = Data(#"{"platform":"windows","desktopServer":"supported","appDiscovery":true,"appLaunch":"supported","files":"read_only","terminal":"supported","sessionControl":"unsupported","displayMode":"unsupported","secureDesktopActive":true}"#.utf8)
    let capabilities = try JSONDecoder().decode(CapabilitiesResponse.self, from: json)
    #expect(capabilities.secureDesktopActive == true)
  }

  @Test func missingOrInvalidTokenBothSurfaceAsUnauthorized() async throws {
    let baseURL = URL(string: "http://capabilities-unauthorized.invalid")!
    let url = URL(string: "http://capabilities-unauthorized.invalid/v1/capabilities")!
    StubURLProtocol.stub(
      "GET", url, status: 401,
      body: Data("{\"error\":\"missing_token\",\"message\":\"no token\"}".utf8)
    )

    await #expect(throws: GnomadBridgeError.unauthorized) {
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

    await #expect(throws: GnomadBridgeError.server(
      status: 503, error: "app_launch_unsupported", message: "no DISPLAY"
    )) {
      try await makeClient().launchApp(baseURL: baseURL, token: "tok-123", id: "some-app")
    }
  }

  @Test func listFilesWithNoPathOmitsTheQueryString() async throws {
    let baseURL = URL(string: "http://files-root.invalid")!
    let url = URL(string: "http://files-root.invalid/v1/files")!
    StubURLProtocol.stub(
      "GET", url, status: 200,
      body: Data("{\"path\":\"/home/bud\",\"entries\":[]}".utf8)
    )

    let listing = try await makeClient().listFiles(baseURL: baseURL, token: "tok-123", path: nil)

    #expect(listing.path == "/home/bud")
    #expect(listing.entries.isEmpty)
  }

  @Test func listFilesWithPathEncodesItAsAQueryItem() async throws {
    let baseURL = URL(string: "http://files-subdir.invalid")!
    var components = URLComponents(string: "http://files-subdir.invalid/v1/files")!
    components.queryItems = [URLQueryItem(name: "path", value: "/home/bud/Desktop")]
    let url = components.url!
    StubURLProtocol.stub(
      "GET", url, status: 200,
      body: Data(
        """
        {"path":"/home/bud/Desktop","entries":[{"name":"notes.txt","path":"/home/bud/Desktop/notes.txt","kind":"file","size":12}]}
        """.utf8
      )
    )

    let listing = try await makeClient().listFiles(baseURL: baseURL, token: "tok-123", path: "/home/bud/Desktop")

    #expect(listing.entries.count == 1)
    #expect(listing.entries[0].kind == "file")
    #expect(listing.entries[0].size == 12)
  }

  @Test func readFileSendsPathInBodyAndDecodesContent() async throws {
    let baseURL = URL(string: "http://files-read.invalid")!
    let url = URL(string: "http://files-read.invalid/v1/files/read")!
    StubURLProtocol.stub(
      "POST", url, status: 200,
      body: Data("{\"path\":\"/home/bud/notes.txt\",\"content\":\"hello\",\"size\":5}".utf8)
    )

    let file = try await makeClient().readFile(baseURL: baseURL, token: "tok-123", path: "/home/bud/notes.txt")

    #expect(file.content == "hello")
    let sent = StubURLProtocol.requestsMade("POST", url)
    let body = try JSONDecoder().decode(ReadFileRequest.self, from: sent.first?.httpBody ?? Data())
    #expect(body.path == "/home/bud/notes.txt")
  }

  @Test func readFileUnsupportedTypeSurfacesTheServerError() async throws {
    let baseURL = URL(string: "http://files-read-binary.invalid")!
    let url = URL(string: "http://files-read-binary.invalid/v1/files/read")!
    StubURLProtocol.stub(
      "POST", url, status: 415,
      body: Data("{\"error\":\"not_utf8\",\"message\":\"Not a text file.\"}".utf8)
    )

    await #expect(throws: GnomadBridgeError.server(
      status: 415, error: "not_utf8", message: "Not a text file."
    )) {
      try await makeClient().readFile(baseURL: baseURL, token: "tok-123", path: "/home/bud/photo.jpg")
    }
  }

  @Test func createTerminalSessionSendsAcknowledgementAndDecodesSession() async throws {
    let baseURL = URL(string: "http://terminal-create.invalid")!
    let url = URL(string: "http://terminal-create.invalid/v1/terminal/sessions")!
    let sessionID = UUID()
    StubURLProtocol.stub(
      "POST", url, status: 201,
      body: Data(
        """
        {"id":"\(sessionID.uuidString)","streamPath":"/v1/terminal/sessions/\(sessionID.uuidString)/stream"}
        """.utf8
      )
    )

    let session = try await makeClient().createTerminalSession(
      baseURL: baseURL, token: "tok-123", acknowledgeHostControl: true
    )

    #expect(session.id == sessionID)
    let sent = StubURLProtocol.requestsMade("POST", url)
    let body = try JSONDecoder().decode(CreateTerminalRequest.self, from: sent.first?.httpBody ?? Data())
    #expect(body.acknowledgeHostControl)
  }

  @Test func createTerminalSessionBusySurfacesTheServerError() async throws {
    let baseURL = URL(string: "http://terminal-busy.invalid")!
    let url = URL(string: "http://terminal-busy.invalid/v1/terminal/sessions")!
    StubURLProtocol.stub(
      "POST", url, status: 409,
      body: Data("{\"error\":\"terminal_busy\",\"message\":\"A terminal session already exists.\"}".utf8)
    )

    await #expect(throws: GnomadBridgeError.server(
      status: 409, error: "terminal_busy", message: "A terminal session already exists."
    )) {
      try await makeClient().createTerminalSession(baseURL: baseURL, token: "tok-123", acknowledgeHostControl: true)
    }
  }
}
