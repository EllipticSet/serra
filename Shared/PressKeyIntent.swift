import AppIntents

/// The keys on the widget.
enum WidgetKey: String, AppEnum {
  case power, mute, volumeDown, volumeUp, back, home, up, down, left, right, ok

  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Key"
  static let caseDisplayRepresentations: [WidgetKey: DisplayRepresentation] = [
    .power: "Power", .mute: "Mute", .volumeDown: "Volume Down", .volumeUp: "Volume Up",
    .back: "Back", .home: "Home", .up: "Up", .down: "Down", .left: "Left", .right: "Right", .ok: "OK",
  ]
}

/// Presses a key from the widget. As an audio intent it runs in the app, which
/// has the TVs, their keys and access to the local network, not in the widget.
struct PressKeyIntent: AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Press a Key"
  static let isDiscoverable = false
  static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
  @available(iOS 27.0, *)
  static var allowedExecutionTargets: IntentExecutionTargets { .main }

  @Parameter(title: "Key") var key: WidgetKey

  init() {}
  init(_ key: WidgetKey) { self.key = key }

  func perform() async throws -> some IntentResult {
    #if !WIDGET_EXTENSION
    if try await !WidgetRemote.press(key) { try await continueInForeground(alwaysConfirm: false) }
    #endif
    return .result()
  }
}
