import Foundation
import Security

/// The secrets that open one TV's dashboard.
struct TVCredentials: Codable, Hashable, Sendable {
  /// `token` in the TV's config.json.
  var token: String?
  /// The key the TV gives a device that signs in with the password.
  var signInKey: String?
}

enum Keychain {
  private static let service = "Serra.TV"

  private static func query(_ id: UUID) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: id.uuidString,
    ]
  }

  static func load(_ id: UUID) -> TVCredentials {
    var ask = query(id)
    ask[kSecReturnData as String] = true
    var result: AnyObject?
    guard SecItemCopyMatching(ask as CFDictionary, &result) == errSecSuccess,
          let data = result as? Data,
          let found = try? JSONDecoder().decode(TVCredentials.self, from: data) else { return TVCredentials() }
    return found
  }

  static func save(_ credentials: TVCredentials, for id: UUID) {
    delete(id)
    guard credentials != TVCredentials(), let data = try? JSONEncoder().encode(credentials) else { return }
    var item = query(id)
    item[kSecValueData as String] = data
    item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    SecItemAdd(item as CFDictionary, nil)
  }

  static func delete(_ id: UUID) {
    SecItemDelete(query(id) as CFDictionary)
  }
}
