import Network
import SwiftUI

/// Has iOS ask to use the local network, and knows when the answer was no.
/// The simulator never asks.
@MainActor @Observable
final class LocalNetwork {
  private(set) var isDenied = false
  private var probe: NWConnection?

  /// There is no API to ask, so this reaches for a neighbour's address: iOS
  /// asks the first time, and only once. The discard port ignores what it gets.
  func ask() {
    probe?.cancel()
    probe = nil
    isDenied = false
    guard let neighbour = TVDiscovery.neighbour() else { return }
    let connection = NWConnection(host: NWEndpoint.Host(neighbour), port: 9, using: .udp)
    probe = connection
    connection.stateUpdateHandler = { [weak self, weak connection] state in
      Task { @MainActor in
        guard let self, let connection, self.probe === connection else { return }
        switch state {
        case .waiting:
          // Kept open: it goes on by itself once access is given.
          self.isDenied = connection.currentPath?.unsatisfiedReason == .localNetworkDenied
        case .ready:
          self.isDenied = false
          connection.send(content: Data([0]), completion: .contentProcessed { _ in connection.cancel() })
        case .failed, .cancelled:
          self.probe = nil
        default:
          break
        }
      }
    }
    connection.start(queue: .main)
  }
}

/// Opens Serra's page in Settings, where the permission is.
struct OpenSettingsButton: View {
  @Environment(\.openURL) private var openURL

  var body: some View {
    Button("Open Settings", systemImage: "gear") {
      if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
  }
}
