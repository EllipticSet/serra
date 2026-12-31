import Foundation
import WidgetKit

/// Sends the widget's keys to the TV in use, while the app stays in the background.
enum WidgetRemote {
  /// False when the app has to open first: it has no TV, or the TV asks for a
  /// password or token.
  static func press(_ key: WidgetKey) async throws -> Bool {
    guard let client = TVStore.savedClient() else { return false }
    do {
      switch key {
      case .power:
        let isAwake = try await client.get("/api/stats")["powerState"]["systemOn"].bool != false
        try await client.control(isAwake ? "powerOff" : "powerOn")
      case .mute:
        let isMuted = try await client.get("/api/stats")["muted"].isTrue
        try await client.control("mute", .bool(!isMuted))
        show(isMuted ? .ready : .muted)
      case .volumeDown, .volumeUp:
        try await client.control("volumeStep", key == .volumeUp ? 1 : -1)
        // Changing the volume can end the mute.
        if WidgetState.current == .muted, let isMuted = try? await client.get("/api/stats")["muted"].bool { show(isMuted ? .muted : .ready) }
      case .back, .home, .up, .down, .left, .right, .ok:
        try await client.control("rcu", .string(key.rawValue))
      }
      return true
    } catch TVError.passwordNeeded, TVError.tokenNeeded {
      return false
    }
  }

  /// Has the widget show the mute, or that there is no TV.
  static func show(_ state: WidgetState) {
    guard state != WidgetState.current else { return }
    WidgetState.current = state
    WidgetCenter.shared.reloadAllTimelines()
  }
}
