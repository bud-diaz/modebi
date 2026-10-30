import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Real `GnomadBridgeClient` over `URLSession`. Request/response shapes
/// come straight from `shared/api/gnomad-openapi.yaml`.
public final class URLSessionGnomadBridgeClient: GnomadBridgeClient {
  private let session: URLSession

  public init(session: URLSession = .shared) {
    self.session = session
  }

  public func health(baseURL: URL) async throws -> Bool {
    _ = try await perform(makeRequest(baseURL: baseURL, path: "/v1/health", method: "GET", token: nil))
    return true
  }

  public func pair(baseURL: URL, code: String) async throws -> PairResponse {
    var request = makeRequest(baseURL: baseURL, path: "/v1/pair", method: "POST", token: nil)
    request.httpBody = try JSONEncoder().encode(PairRequest(code: code))
    return try await decode(request)
  }

  public func capabilities(baseURL: URL, token: String) async throws -> CapabilitiesResponse {
    try await decode(makeRequest(baseURL: baseURL, path: "/v1/capabilities", method: "GET", token: token))
  }

  public func displayMode(baseURL: URL, token: String) async throws -> DisplayModeResponse {
    try await decode(makeRequest(baseURL: baseURL, path: "/v1/display/mode", method: "GET", token: token))
  }

  public func setDisplayMode(baseURL: URL, token: String, mode: DisplayMode) async throws -> DisplayModeResponse {
    var request = makeRequest(baseURL: baseURL, path: "/v1/display/mode", method: "POST", token: token)
    request.httpBody = try JSONEncoder().encode(DisplayModeRequest(mode: mode))
    return try await decode(request)
  }

  public func prepareDesktopSession(
    baseURL: URL, token: String, width: Int, height: Int
  ) async throws -> DesktopSessionResponse {
    var request = makeRequest(baseURL: baseURL, path: "/v1/desktop/session", method: "POST", token: token)
    request.httpBody = try JSONEncoder().encode(
      DesktopSessionRequest(mode: .primaryMirror, width: width, height: height)
    )
    return try await decode(request)
  }

  public func listApps(baseURL: URL, token: String) async throws -> [HostApp] {
    try await decode(makeRequest(baseURL: baseURL, path: "/v1/apps", method: "GET", token: token))
  }

  public func launchApp(baseURL: URL, token: String, id: String) async throws -> LaunchResponse {
    let encodedID = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
    return try await decode(
      makeRequest(baseURL: baseURL, path: "/v1/apps/\(encodedID)/launch", method: "POST", token: token)
    )
  }

  public func listFiles(baseURL: URL, token: String, path: String?) async throws -> DirectoryListing {
    let listingURL = URL(string: "/v1/files", relativeTo: baseURL) ?? baseURL
    var components = URLComponents(url: listingURL, resolvingAgainstBaseURL: true)
    if let path {
      components?.queryItems = [URLQueryItem(name: "path", value: path)]
    }
    guard let url = components?.url else {
      throw GnomadBridgeError.network("Could not build the files request URL.")
    }
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    return try await decode(request)
  }

  public func readFile(baseURL: URL, token: String, path: String) async throws -> TextFileResponse {
    var request = makeRequest(baseURL: baseURL, path: "/v1/files/read", method: "POST", token: token)
    request.httpBody = try JSONEncoder().encode(ReadFileRequest(path: path))
    return try await decode(request)
  }

  public func createTerminalSession(
    baseURL: URL, token: String, acknowledgeHostControl: Bool
  ) async throws -> TerminalSession {
    var request = makeRequest(baseURL: baseURL, path: "/v1/terminal/sessions", method: "POST", token: token)
    request.httpBody = try JSONEncoder().encode(CreateTerminalRequest(acknowledgeHostControl: acknowledgeHostControl))
    return try await decode(request)
  }

  private func makeRequest(baseURL: URL, path: String, method: String, token: String?) -> URLRequest {
    let url = URL(string: path, relativeTo: baseURL) ?? baseURL
    var request = URLRequest(url: url)
    request.httpMethod = method
    if let token {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    if method == "POST" {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    return request
  }

  private func perform(_ request: URLRequest) async throws -> Data {
    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch {
      throw GnomadBridgeError.network(error.localizedDescription)
    }
    guard let http = response as? HTTPURLResponse else {
      throw GnomadBridgeError.network("No HTTP response received.")
    }
    guard (200...299).contains(http.statusCode) else {
      throw Self.serverError(status: http.statusCode, body: data)
    }
    return data
  }

  private func decode<T: Decodable>(_ request: URLRequest) async throws -> T {
    let data = try await perform(request)
    do {
      return try JSONDecoder().decode(T.self, from: data)
    } catch {
      throw GnomadBridgeError.decoding(error.localizedDescription)
    }
  }

  /// `401`/`403` collapse to `.unauthorized` regardless of body shape --
  /// see `GnomadBridgeError`'s doc comment for why. Every other non-2xx
  /// status decodes `auth.rs`/`lib.rs`'s shared `{error, message}` body,
  /// falling back to a generic message if the body doesn't parse (e.g. a
  /// proxy error page instead of `gnomadd` itself).
  private static func serverError(status: Int, body: Data) -> GnomadBridgeError {
    struct Body: Decodable {
      var error: String
      var message: String
    }
    if status == 401 || status == 403 {
      return .unauthorized
    }
    let decoded = try? JSONDecoder().decode(Body.self, from: body)
    return .server(
      status: status,
      error: decoded?.error ?? "unknown_error",
      message: decoded?.message ?? "Request failed with status \(status)."
    )
  }
}
