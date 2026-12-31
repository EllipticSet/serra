import Foundation

struct FoundTV: Identifiable, Hashable, Sendable {
  var host: String
  var port: Int
  var name: String?
  var version: String?
  var locked = false
  var id: String { "\(host):\(port)" }
}

/// Looks for Glasshouse on the home network by asking each address on the
/// phone's own /24 on port 8080. Multicast would need an Apple entitlement.
enum TVDiscovery {
  private enum Answer {
    case found(FoundTV)
    case somethingElse
    case silent(String)
  }

  static func scan(port: Int = 8080) -> AsyncStream<FoundTV> {
    AsyncStream { continuation in
      let task = Task.detached {
        var hosts = localPrefixes().flatMap { prefix in (1...254).map { "\(prefix).\($0)" } }
        // Asked again with more patience: the first pass can run out of time
        // while iOS is still asking to use the local network.
        for timeout in [1.5, 3.0] where !Task.isCancelled {
          hosts = await pass(hosts, port: port, timeout: timeout) { continuation.yield($0) }
        }
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  /// Asks every host and gives back those that didn't answer in time.
  private static func pass(_ hosts: [String], port: Int, timeout: TimeInterval, found: (FoundTV) -> Void) async -> [String] {
    var silent: [String] = []
    await withTaskGroup(of: Answer.self) { group in
      var waiting = hosts.makeIterator()
      for _ in 0..<48 {
        guard let host = waiting.next() else { break }
        group.addTask { await probe(host: host, port: port, timeout: timeout) }
      }
      while let answer = await group.next() {
        switch answer {
        case .found(let tv): found(tv)
        case .silent(let host): silent.append(host)
        case .somethingElse: break
        }
        if !Task.isCancelled, let host = waiting.next() {
          group.addTask { await probe(host: host, port: port, timeout: timeout) }
        }
      }
    }
    return silent
  }

  private static func probe(host: String, port: Int, timeout: TimeInterval) async -> Answer {
    let client = TVClient(host: host, port: port)
    do {
      let caps = try await client.get("/api/caps", timeout: timeout)
      guard caps["version"].string != nil, caps["allowControl"].bool != nil else { return .somethingElse }
      let stats = try? await client.get("/api/stats", timeout: 6)
      return .found(FoundTV(host: host, port: port, name: stats?["device"]["name"].string, version: caps["version"].string))
    } catch TVError.passwordNeeded, TVError.tokenNeeded {
      return .found(FoundTV(host: host, port: port, locked: true))
    } catch TVError.unreachable {
      return .silent(host)
    } catch {
      return .somethingElse
    }
  }

  /// The address next to this iPhone's own, whether or not anything is there.
  static func neighbour() -> String? {
    localAddresses().first.map { "\($0.prefix).\($0.host ^ 1)" }
  }

  private static func localPrefixes() -> [String] {
    var prefixes: [String] = []
    for address in localAddresses() where !prefixes.contains(address.prefix) { prefixes.append(address.prefix) }
    return prefixes
  }

  /// The phone's own IPv4 addresses, split before the last number.
  private static func localAddresses() -> [(prefix: String, host: UInt8)] {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0 else { return [] }
    defer { freeifaddrs(list) }
    var addresses: [(prefix: String, host: UInt8)] = []
    var cursor = list
    while let item = cursor?.pointee {
      cursor = item.ifa_next
      guard let address = item.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
            String(cString: item.ifa_name).hasPrefix("en") else { continue }
      var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
      guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
      let parts = String(cString: text).split(separator: ".")
      guard parts.count == 4, parts[0] != "169", let host = UInt8(parts[3]) else { continue }
      addresses.append((parts.prefix(3).joined(separator: "."), host))
    }
    return addresses
  }
}
