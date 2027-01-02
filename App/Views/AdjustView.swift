import SwiftUI

/// The everyday picture and sound controls, with the way to the TV's full settings.
struct AdjustView: View {
  @Environment(TVStore.self) private var store

  @State private var page: Page?
  @State private var common = Common()
  @AppStorage("adjust.showsPicture") private var showsPicture = false
  @AppStorage("adjust.showsSound") private var showsSound = false

  /// The settings of LG's worth having at hand, as Glasshouse describes them.
  private struct Common {
    static let picture = ["contrast", "brightness", "color", "truMotionMode"]
    static let sound = ["soundMode", "autoVolume", "supportATMOS"]

    var tv: UUID?
    var rows: [JSON] = []
  }

  /// What the rows depend on: when it changes, they are read again.
  private struct CommonKey: Hashable {
    var tv: UUID?
    var isReady: Bool
    var revision: Int
    var showing: [JSON]
  }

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
          Section {
            picture
            sound
            sleep.disabled(isOff)
          }
          Section("More Settings") {
            ForEach(Page.allCases.filter { $0 != .picture && $0 != .sound }, id: \.self) { page in
              NavigationLink(value: page) { Label(page.title, systemImage: page.symbol) }
            }
          }
        }
        .listStyle(.insetGrouped)
        .task(id: commonKey) { await loadCommon() }
      }
      .navigationTitle("Adjust")
    } detail: { page in
      TVSettingsView(title: page.title, source: page.source)
    }
  }

  private var isOff: Bool { !store.canControl || !store.isAwake }

  private var commonKey: CommonKey {
    let stats = store.stats
    return CommonKey(tv: store.selectedID, isReady: store.isOnline && store.isAwake, revision: store.settingsRevision,
                     showing: [stats["app_id"], stats["picture"]["mode_raw"], stats["picture"]["dynamicRange"], stats["sound"]["output_raw"]])
  }

  private func loadCommon() async {
    guard let client = store.client, let tv = store.selectedID, store.isOnline, store.isAwake else { return }
    async let picture = try? client.get("/api/picture", timeout: 15)
    async let sound = try? client.get("/api/lgsettings", query: ["section": "sound"], timeout: 15)
    let answers = await (picture, sound)
    guard !Task.isCancelled, tv == store.selectedID else { return }
    // One that failed leaves its rows as they were.
    let old = common.tv == tv ? common.rows : []
    let rows = (answers.0?["rows"].array ?? old.filter { Common.picture.contains($0["id"].string ?? "") })
      + (answers.1?["rows"].array ?? old.filter { Common.sound.contains($0["id"].string ?? "") })
    common = Common(tv: tv, rows: rows)
  }

  /// Those the TV has, in this order.
  private func settings(_ ids: [String]) -> some View {
    let rows = common.tv == store.selectedID ? common.rows : []
    let shown = ids.filter { id in
      rows.contains { $0["id"].string == id && ["switch", "choice", "number"].contains($0["type"].string ?? "") }
    }
    return ForEach(shown, id: \.self) { id in
      SettingRow(row: rows.first { $0["id"].string == id } ?? .null, showsDetail: false) { row, key, value in
        if let index = common.rows.firstIndex(where: { $0["id"] == row["id"] }) { common.rows[index][key] = value }
        store.run("lgSetting", .object(["id": row["id"], key: value]))
      }
    }
  }

  private func link(_ title: LocalizedStringKey, to page: Page) -> some View {
    NavigationLink(value: page) { Label(title, systemImage: page.symbol) }.id(page)
  }

  private var picture: some View {
    let state = store.stats["picture"], mode = store.reading("pictureMode", state["mode_raw"])
    return DisclosureGroup(isExpanded: $showsPicture) {
      pictureControls.disabled(isOff)
      link("All Picture Settings", to: .picture)
    } label: {
      LabeledContent("Picture", value: state["modes"].array.first { $0["value"] == mode }?["label"].string ?? mode.string ?? "")
    }
  }

  @ViewBuilder private var pictureControls: some View {
    let state = store.stats["picture"]
    Group {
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
      settings(Common.picture)
      Button(store.isScreenOff ? "Turn Screen On" : "Turn Screen Off, Keep Sound", systemImage: store.isScreenOff ? "sun.max.fill" : "moon.fill") {
        store.run(store.isScreenOff ? "screenOn" : "screenOff")
      }
      if let range = state["dynamicRange"].string {
        Text("Now showing \(range).").font(.footnote).foregroundStyle(.secondary)
      }
    }
  }

  private var sound: some View {
    let state = store.stats["sound"], output = store.reading("soundOutput", state["output_raw"])
    return DisclosureGroup(isExpanded: $showsSound) {
      soundControls.disabled(isOff)
      link("All Sound Settings", to: .sound)
    } label: {
      LabeledContent("Sound", value: state["outputs"].array.first { $0["id"] == output }?["name"].string ?? state["output"].string ?? "")
    }
  }

  private var soundControls: some View {
    Group {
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
      settings(Common.sound)
    }
  }

  private var sleep: some View {
    let minutes = [10, 30, 60, 90, 120].map { count in
      ("\(count)", Duration.seconds(count * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
    }
    let current = store.reading("sleepTimer", store.stats["sleepTimer"])
    return picker("Sleep Timer", [("off", String(localized: "Off"))] + minutes, current.string ?? current.int.map(String.init) ?? "off") {
      store.run("sleepTimer", .string($0), hold: "sleepTimer")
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
