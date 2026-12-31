import Foundation

/// A TV the user added. Its token and sign-in key live in the keychain.
struct SavedTV: Codable, Identifiable, Hashable, Sendable {
  var id = UUID()
  var name: String
  var host: String
  var port: Int
  var isDemo = false

  var address: String {
    let shown = host.contains(":") ? "[\(host)]" : host
    return "\(shown):\(port)"
  }

  static func demo() -> SavedTV {
    SavedTV(name: String(localized: "Demo TV"), host: "demo", port: 8080, isDemo: true)
  }
}

/// What someone can type or paste: an IP address, a name, or the dashboard's
/// link, which may carry the token.
struct TVAddress: Hashable {
  var host: String
  var port: Int
  var token: String?

  init(host: String, port: Int = 8080, token: String? = nil) {
    self.host = host
    self.port = port
    self.token = token
  }

  init?(_ text: String) {
    var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    if !text.contains("://") { text = "http://" + text }
    guard let parts = URLComponents(string: text), parts.scheme?.lowercased() == "http",
          var host = parts.host, !host.isEmpty, !host.contains(" ") else { return nil }
    if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
    self.host = host
    port = parts.port ?? 8080
    token = parts.queryItems?.first { $0.name == "k" }?.value
  }
}
