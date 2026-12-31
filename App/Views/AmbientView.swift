import SwiftUI

/// The apps that light the room with what is on screen: Hue Sync and PicCap.
/// Shows only the one the TV has, and only the settings it reports.
struct AmbientView: View {
  @Environment(TVStore.self) private var store
  /// Hue Sync takes one change at a time, and none while it starts.
  @State private var isBusy = false
  @State private var isStarting = false

  var body: some View {
    let hue = store.stats["huesyncStreaming"], capture = store.stats["piccapCapture"]
    Form {
      if !hue.isNull { hueSync(hue) }
      if !capture.isNull {
        Section {
          Toggle("Screen Capture", isOn: Binding(
            get: { store.reading("piccap", capture["running"]).isTrue },
            set: { store.run("piccap", .bool($0), hold: "piccap", timeout: 30) }))
        } header: {
          Text(verbatim: "PicCap")
        } footer: {
          Text("Sends the colors on screen to Hyperion or HyperHDR, which light the room.")
        }
        .disabled(!store.canControl || capture["writable"].bool == false)
      }
      Section {
        DashboardLink(label: "On the Web Dashboard", tab: "ambient", title: "Ambient Light")
      } footer: {
        if hue.isNull, capture.isNull { Text("Neither Hue Sync nor PicCap answers on the TV right now.") }
      }
    }
    .navigationTitle("Ambient Light")
    .navigationBarTitleDisplayMode(.inline)
  }

  @ViewBuilder private func hueSync(_ hue: JSON) -> some View {
    let settings = hue["settings"], isReady = Self.isReady(hue["diagnostics"])
    let isLocked = !store.canControl || hue["writable"].bool == false || !isReady || isBusy
    let areas = settings["ec_list"].array.compactMap { area in area["id"].string.map { (JSON.string($0), area["name"].string ?? $0) } }

    Section {
      Toggle(isOn: Binding(get: { store.reading("huesync", hue["streaming"]).isTrue }, set: power)) {
        HStack {
          Text("Sync with the Screen")
          if isStarting { ProgressView() }
        }
      }
      .disabled(isLocked)
    } header: {
      Text(verbatim: "Hue Sync")
    } footer: {
      if isReady {
        Text("Your Philips Hue lights follow the colors on screen. Starting can take a few seconds.")
      } else {
        Text("Hue Sync is busy or not ready. Check that its bridge is on and connected.")
      }
    }

    if ["brightness", "intensity", "sync_mode"].contains(where: { !settings[$0].isNull }) || (!settings["current_ec"].isNull && !areas.isEmpty) {
      Section {
        if let brightness = reading("brightness", settings).double {
          TVSlider(title: Text("Brightness"), value: brightness, range: 0...100, low: "sun.min", high: "sun.max",
                   format: { (Double($0) / 100).formatted(.percent) }) { change("brightness", .number($0)) }
            .disabled(isLocked || isStale("brightness", settings))
        }
        choice("Intensity", "intensity", settings, isLocked: isLocked, [
          (0, String(localized: "Subtle")), (1, String(localized: "Moderate")), (2, String(localized: "High")), (3, String(localized: "Extreme")),
        ])
        choice("Mode", "sync_mode", settings, isLocked: isLocked, [("0", String(localized: "Video")), ("1", String(localized: "Game"))])
        if !areas.isEmpty {
          choice("Entertainment Area", "current_ec", settings, isLocked: isLocked || isStale("ec_list", settings), areas)
        }
      }
    }
    if ["background_lightning_video", "background_lightning_games"].contains(where: { !settings[$0].isNull }) {
      Section("Background Light") {
        toggle("With Video", "background_lightning_video", settings, isLocked: isLocked)
        toggle("With Games", "background_lightning_games", settings, isLocked: isLocked)
      }
    }
    if ["auto_start", "auto_start_notification"].contains(where: { !settings[$0].isNull }) {
      Section {
        toggle("Start Automatically", "auto_start", settings, isLocked: isLocked)
        toggle("Say When It Starts", "auto_start_notification", settings, isLocked: isLocked)
      }
    }
  }

  @ViewBuilder
  private func choice(_ title: LocalizedStringKey, _ key: String, _ settings: JSON, isLocked: Bool, _ choices: [(JSON, String)]) -> some View {
    let value = reading(key, settings)
    if !value.isNull {
      Picker(title, selection: Binding(get: { value }, set: { if $0 != value { change(key, $0) } })) {
        // A value outside the list still shows, rather than an empty picker.
        if !choices.contains(where: { $0.0 == value }) { Text(value.string ?? value.int?.formatted() ?? "–").tag(value) }
        ForEach(choices, id: \.0) { Text($0.1).tag($0.0) }
      }
      .pickerStyle(.menu)
      .disabled(isLocked || isStale(key, settings))
    }
  }

  @ViewBuilder private func toggle(_ title: LocalizedStringKey, _ key: String, _ settings: JSON, isLocked: Bool) -> some View {
    if let isOn = reading(key, settings).bool {
      Toggle(title, isOn: Binding(get: { isOn }, set: { change(key, .bool($0)) }))
        .disabled(isLocked || isStale(key, settings))
    }
  }

  private static func isReady(_ state: JSON) -> Bool {
    !state["busy"].isTrue && !["ready", "supported"].contains { state["ready"][$0].bool == false }
      && !["Connected", "Authorized"].contains { state["bridge"][$0].bool == false }
  }

  /// Whether the TV could not read this one again, and so refuses a change.
  private func isStale(_ key: String, _ settings: JSON) -> Bool { settings["_stale"].array.contains(.string(key)) }

  private func reading(_ key: String, _ settings: JSON) -> JSON {
    settings[key].isNull ? .null : store.reading("huesync.\(key)", settings[key])
  }

  private func power(_ on: Bool) {
    isBusy = true
    isStarting = on
    Task {
      await store.send("huesync", .bool(on), hold: "huesync", timeout: 45)
      isBusy = false
      isStarting = false
    }
  }

  private func change(_ key: String, _ value: JSON) {
    isBusy = true
    Task {
      await store.send("huesyncSetting", ["key": .string(key), "value": value], hold: "huesync.\(key)", holding: value, timeout: 30)
      isBusy = false
    }
  }
}
