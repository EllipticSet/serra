import Foundation

enum TVError: LocalizedError, Equatable {
  case unreachable
  case passwordNeeded
  case tokenNeeded
  case wrongPassword
  case tooManyTries
  case notGlasshouse
  /// This version of Glasshouse, or this TV, doesn't have what was asked for.
  case notOffered
  case refused(String?)

  var errorDescription: String? {
    switch self {
    case .unreachable: String(localized: "Can’t reach the TV. Check that it’s on and on the same network.")
    case .passwordNeeded: String(localized: "This TV asks for its dashboard password.")
    case .tokenNeeded: String(localized: "This TV asks for its token.")
    case .wrongPassword: String(localized: "That password isn’t right.")
    case .tooManyTries: String(localized: "Too many tries. Wait a minute, then try again.")
    case .notGlasshouse: String(localized: "Something answered at this address, but it isn’t Glasshouse.")
    case .notOffered: String(localized: "This version of Glasshouse doesn’t offer this. Updating it may add it.")
    case .refused(let reason): reason ?? String(localized: "The TV didn’t accept the command.")
    }
  }
}

/// Talks to Glasshouse's HTTP API on one TV.
struct TVClient: Sendable {
  static let signInCookie = "glasshouse_signin"

  let host: String
  let port: Int
  var credentials = TVCredentials()
  var demo: DemoTV?

  private static let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.httpCookieAcceptPolicy = .never
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.waitsForConnectivity = false
    return URLSession(configuration: config)
  }()

  /// The server translates its own labels where it has the language. Kept as a
  /// string of the app's, so both are always in the same one.
  static let language = String(localized: "server.language", defaultValue: "en",
                               comment: "The two-letter code of the language this file is in, such as en or it")

  func url(_ path: String, query: [String: String] = [:], scheme: String = "http") -> URL? {
    var parts = URLComponents()
    parts.scheme = scheme
    parts.host = host.contains(":") ? "[\(host)]" : host
    parts.port = port
    parts.path = path
    if !query.isEmpty { parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
    return parts.url
  }

  func request(_ url: URL, timeout: TimeInterval = 8) -> URLRequest {
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue(Self.language, forHTTPHeaderField: "X-Glasshouse-Lang")
    if let token = credentials.token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    if let key = credentials.signInKey { request.setValue("\(Self.signInCookie)=\(key)", forHTTPHeaderField: "Cookie") }
    return request
  }

  func get(_ path: String, query: [String: String] = [:], timeout: TimeInterval = 8) async throws -> JSON {
    if let demo { return await demo.get(path, query: query) }
    guard let url = url(path, query: query) else { throw TVError.unreachable }
    return try await decode(perform(request(url, timeout: timeout)))
  }

  @discardableResult
  func post(_ path: String, _ body: JSON, timeout: TimeInterval = 15) async throws -> JSON {
    let answer: JSON
    if let demo {
      answer = await demo.post(path, body)
    } else {
      answer = try await decode(perform(postRequest(path, body, timeout: timeout)))
    }
    guard answer["ok"].bool != false else { throw TVError.refused(answer["error"].string) }
    return answer
  }

  @discardableResult
  func control(_ action: String, _ value: JSON = nil, timeout: TimeInterval = 15) async throws -> JSON {
    try await post("/api/control", ["action": .string(action), "value": value], timeout: timeout)
  }

  func data(_ path: String, query: [String: String] = [:]) async -> Data? {
    guard demo == nil, let url = url(path, query: query),
          let (data, response) = try? await perform(request(url)), response.statusCode == 200 else { return nil }
    return data
  }

  /// An image at an address the TV gave, such as `/api/iptv/logo?pl=…`.
  func image(at address: String) async -> Data? {
    if let demo { return await demo.image(at: address) }
    guard address.hasPrefix("/api/"), let url = URL(string: address, relativeTo: url("/")),
          let (data, response) = try? await perform(request(url)), response.statusCode == 200 else { return nil }
    return data
  }

  /// Puts the owner's picture on the TV, under the name Glasshouse finds it by.
  func uploadPicture(_ png: Data, name: String) async throws {
    if let demo { return await demo.keep(png, name: name) }
    guard let url = url("/api/home/card-icons/upload", query: ["name": name]) else { throw TVError.unreachable }
    var request = request(url, timeout: 30)
    request.httpMethod = "POST"
    request.setValue("image/png", forHTTPHeaderField: "Content-Type")
    request.httpBody = png
    let answer = try await decode(perform(request))
    guard answer["ok"].bool != false else { throw TVError.refused(answer["error"].string) }
  }

  /// Signs in with the dashboard's password and gives back this device's key.
  func signIn(password: String) async throws -> String? {
    let (data, response) = try await perform(postRequest("/api/signin", ["action": "in", "password": .string(password)], timeout: 15))
    let answer = (try? JSONDecoder().decode(JSON.self, from: data)) ?? JSON.null
    guard answer["ok"].isTrue else {
      throw answer["error"].string == "wait" ? TVError.tooManyTries : TVError.wrongPassword
    }
    let cookie = response.value(forHTTPHeaderField: "Set-Cookie") ?? ""
    return cookie.firstMatch(of: /glasshouse_signin=([0-9a-f]{64})/).map { String($0.1) }
  }

  private func postRequest(_ path: String, _ body: JSON, timeout: TimeInterval) throws -> URLRequest {
    guard let url = url(path) else { throw TVError.unreachable }
    var request = request(url, timeout: timeout)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(body)
    return request
  }

  private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    do {
      let (data, response) = try await Self.session.data(for: request)
      guard let response = response as? HTTPURLResponse else { throw TVError.notGlasshouse }
      return (data, response)
    } catch let error as TVError {
      throw error
    } catch {
      if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw CancellationError() }
      throw TVError.unreachable
    }
  }

  private func decode(_ reply: (Data, HTTPURLResponse)) throws -> JSON {
    let (data, response) = reply
    let json = try? JSONDecoder().decode(JSON.self, from: data)
    if response.statusCode == 401 {
      if response.value(forHTTPHeaderField: "X-Glasshouse-Sign-In") != nil { throw TVError.passwordNeeded }
      // Routers and other devices answer 401 too, but not in this form.
      throw json?["ok"].bool == false ? TVError.tokenNeeded : TVError.notGlasshouse
    }
    guard let json else { throw TVError.notGlasshouse }
    if response.statusCode == 404, json["error"].string == "not found" { throw TVError.notOffered }
    if response.statusCode >= 400 { throw TVError.refused(json["error"].string) }
    return json
  }
}
