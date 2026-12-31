import SwiftUI

/// The everyday picture and sound controls, with the TV's full settings below.
struct AdjustView: View {
  @Environment(TVStore.self) private var store

  @State private var page: Page?

  /// The TV's full settings, by subject.
  private enum Page: CaseIterable {
    case picture, sound, game, hdmi, devices, timers, access, pointer

    var title: LocalizedStringKey {
      switch self {
      case .picture: "Picture"
      case .sound: "Sound"
      case .game: "Game"
      case .hdmi: "HDMI"
      case .devices: "Devices"
      case .timers: "Timers"
      case .access: "Subtitles and Accessibility"
      case .pointer: "Pointer"
      }
    }

    var symbol: String {
      switch self {
      case .picture: "photo.tv"
      case .sound: "hifispeaker.fill"
      case .game: "gamecontroller.fill"
      case .hdmi: "cable.connector"
      case .devices: "link"
      case .timers: "timer"
      case .access: "accessibility"
      case .pointer: "hand.point.up.left.fill"
      }
    }

    var source: TVSettingsView.Source {
      switch self {
      case .picture: .picture
      case .sound: .sections(["sound", "equaliser"])
      case .game: .sections(["game"])
      case .hdmi: .sections(["hdmi"])
      case .devices: .sections(["devices"])
      case .timers: .sections(["timers"])
      case .access: .sections(["subtitles", "accessibility"])
      case .pointer: .sections(["pointer"])
      }
    }
  }

  var body: some View {
    ListAndPage(page: $page, first: store.isOnline ? .picture : nil) { page in
      WhenConnected {
        List(selection: page) {
          Group {
            picture
            sound
            sleep
          }
          .disabled(!store.canControl || !store.isAwake)
          Section("All Settings") {
            ForEach(Page.allCases, id: \.self) { page in
              NavigationLink(value: page) { Label(page.title, systemImage: page.symbol) }
            }
          }
        }
        .listStyle(.insetGrouped)
      }
      .navigationTitle("Adjust")
    } detail: { page in
      TVSettingsView(title: page.title, source: page.source)
    }
  }

  @ViewBuilder private var picture: some View {
    let state = store.stats["picture"]
    Section {
      if let light = store.reading("backlight", state["backlight"]).double {
        TVSlider(title: store.isOLED ? Text("OLED Light") : Text("Backlight"), value: light, range: 0...100,
                 low: "sun.min", high: "sun.max.fill") {
          store.run("backlight", .number($0), hold: "backlight")
        }
      }
      let modes = choices(state["modes"].array, id: "value", name: "label")
      if !modes.isEmpty {
        picker("Picture Mode", modes, store.reading("pictureMode", state["mode_raw"]).string ?? "") {
          store.run("pictureMode", .string($0), hold: "pictureMode")
        }
      }
      picker("Energy Saving", [
        ("auto", String(localized: "Auto")), ("off", String(localized: "Off")), ("min", String(localized: "Minimum")),
        ("med", String(localized: "Medium")), ("max", String(localized: "Maximum")),
      ], store.reading("energySaving", state["energySaving"]).string ?? "off") {
        store.run("energySaving", .string($0), hold: "energySaving")
      }
      Button(store.isScreenOff ? "Turn Screen On" : "Turn Screen Off, Keep Sound", systemImage: store.isScreenOff ? "sun.max.fill" : "moon.fill") {
        store.run(store.isScreenOff ? "screenOn" : "screenOff")
      }
    } header: {
      Text("Picture")
    } footer: {
      if let range = state["dynamicRange"].string { Text("Now showing \(range).") }
    }
  }

  private var sound: some View {
    Section("Sound") {
      if let volume = store.volume {
        TVSlider(title: Text("Volume"), value: volume, range: 0...100, low: "speaker.fill", high: "speaker.wave.3.fill") {
          store.run("volume", .number($0), hold: "volume")
        }
      }
      Toggle("Mute", isOn: Binding(get: { store.isMuted }, set: { store.run("mute", .bool($0), hold: "muted") }))
      let outputs = choices(store.stats["sound"]["outputs"].array, id: "id", name: "name")
      if !outputs.isEmpty {
        picker("Output", outputs, store.reading("soundOutput", store.stats["sound"]["output_raw"]).string ?? "") {
          store.run("soundOutput", .string($0), hold: "soundOutput")
        }
      } else if let output = store.stats["sound"]["output"].string {
        LabeledContent("Output", value: output)
      }
    }
  }

  private var sleep: some View {
    Section {
      let minutes = [10, 30, 60, 90, 120].map { count in
        ("\(count)", Duration.seconds(count * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
      }
      let current = store.reading("sleepTimer", store.stats["sleepTimer"])
      picker("Sleep Timer", [("off", String(localized: "Off"))] + minutes, current.string ?? current.int.map(String.init) ?? "off") {
        store.run("sleepTimer", .string($0), hold: "sleepTimer")
      }
    }
  }

  private func choices(_ list: [JSON], id: String, name: String) -> [(String, String)] {
    list.compactMap { item in item[id].string.map { ($0, item[name].string ?? $0) } }
  }

  private func picker(_ title: LocalizedStringKey, _ choices: [(String, String)], _ value: String,
                      set: @escaping (String) -> Void) -> some View {
    // A value outside the list still shows, rather than an empty picker.
    let known = choices.contains { $0.0 == value } || value.isEmpty
    return Picker(title, selection: Binding(get: { value }, set: { if $0 != value { set($0) } })) {
      if !known { Text(value).tag(value) }
      if value.isEmpty { Text(verbatim: "–").tag("") }
      ForEach(choices, id: \.0) { Text($0.1).tag($0.0) }
    }
    .pickerStyle(.menu)
  }
}

/// A slider that follows the finger and tells the TV once it is let go.
struct TVSlider: View {
  let title: Text
  let value: Double
  let range: ClosedRange<Double>
  var low: String?
  var high: String?
  var format: (Int) -> String = { $0.formatted() }
  let commit: (Double) -> Void
  @State private var dragged: Double?
  @State private var isEditing = false

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        title
        Spacer()
        Text(format(Int(shown.rounded()))).monospacedDigit().foregroundStyle(.secondary)
      }
      .accessibilityHidden(true)
      Slider(value: Binding(get: { shown }, set: change), in: range) {
        title
      } minimumValueLabel: {
        symbol(low)
      } maximumValueLabel: {
        symbol(high)
      } onEditingChanged: { editing in
        isEditing = editing
        if !editing { finish() }
      }
      .accessibilityValue(format(Int(shown.rounded())))
    }
  }

  private var shown: Double { min(max(dragged ?? value, range.lowerBound), range.upperBound) }

  private func change(_ new: Double) {
    dragged = new
    // VoiceOver changes the value without a drag to end.
    if !isEditing { finish() }
  }

  private func finish() {
    guard let new = dragged?.rounded() else { return }
    if new != value.rounded() { commit(new) }
    dragged = nil
  }

  @ViewBuilder private func symbol(_ name: String?) -> some View {
    if let name { Image(systemName: name).foregroundStyle(.secondary).accessibilityHidden(true) }
  }
}
