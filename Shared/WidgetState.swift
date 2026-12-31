import Foundation
import notify

/// What the widget shows, as the app last knew. It travels in a Darwin
/// notification's state, since the app is also signed by sideloading tools
/// that would leave it without an App Group. The system forgets it once
/// neither the app nor the widget is running, and it reads as ready.
enum WidgetState: UInt64 {
  case ready = 0, muted, noTV

  private static let token: Int32? = {
    var token: Int32 = 0
    let status = notify_register_check("org.bg.serra.widget", &token)
    return status == UInt32(NOTIFY_STATUS_OK) ? token : nil
  }()

  static var current: WidgetState {
    get {
      var state: UInt64 = 0
      guard let token, notify_get_state(token, &state) == UInt32(NOTIFY_STATUS_OK) else { return .ready }
      return WidgetState(rawValue: state) ?? .ready
    }
    set {
      guard let token else { return }
      notify_set_state(token, newValue.rawValue)
    }
  }
}
