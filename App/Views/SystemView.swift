import SwiftUI

/// What the TV does while it is off, and what switches it off. Shows only the
/// settings the TV reports.
struct SystemView: View {
  @Environment(TVStore.self) private var store
  /// The setting waiting for a yes before it is turned off.
  @State private var risky: Setting?

  /// Named as Glasshouse's action and reading both are.
  private enum Setting: String {
    case alwaysReady, quickBoot, wakeOnLan

    var title: String {
      switch self {
      case .alwaysReady: String(localized: "Stay Connected When Off")
      case .quickBoot: String(localized: "Quick Boot")
      case .wakeOnLan: String(localized: "Wake-on-LAN")
      }
    }
  }

  var body: some View {
    let stats = store.stats
    Form {
      Group {
        if has(.alwaysReady) || has(.quickBoot) || has(.wakeOnLan) {
          Section("When the TV Is Off") {
            guarded(.alwaysReady, "Keeps the TV on the network with the screen dark. Uses more power than normal standby.")
            if isOn(.alwaysReady), let start = store.reading("alwaysReadyOffStart", stats["alwaysReadyOff"]["start"]).string {
              nightlyHours(start)
            }
            guarded(.quickBoot, "A light sleep instead of shutting down, so the TV comes back faster. LG calls it Quick Start+.")
            guarded(.wakeOnLan, "Lets devices on your network switch the TV on from standby. Needs Quick Boot.")
          }
        }
        if let screen = stats["alwaysReadyScreen"].bool {
          Section {
            Toggle("Always Ready", isOn: Binding(
              get: { store.reading("alwaysReadyScreen", .bool(screen)).isTrue },
              set: { store.run("alwaysReadyScreen", .bool($0), hold: "alwaysReadyScreen") }))
          } footer: {
            Text("Switched off with the remote, the TV shows a clock or artwork instead of going dark. It uses almost as much power as when it’s on. The first time, the TV asks for OK on the remote.")
          }
        }
        if let light = stats["lights"]["standby"].bool {
          Section {
            Toggle("Standby Light", isOn: Binding(
              get: { store.reading("standbyLight", .bool(light)).isTrue },
              set: { store.run("standbyLight", .bool($0), hold: "standbyLight") }))
          } footer: {
            Text("The small light on the front while the TV is off. It does nothing on a TV without one.")
          }
        }
      }
      .disabled(!store.canControl)
      Section("Switch Off by Itself") {
        NavigationLink { PerTV { IdleOffView() } } label: { Label("When Nobody Uses the Remote", systemImage: "powersleep") }
        NavigationLink { PerTV { ScreenTimeView() } } label: { Label("Screen Time Limits", systemImage: "hourglass") }
      }
      Section {
        DashboardLink(label: "All System Settings", tab: "advanced", title: "System")
      }
    }
    .navigationTitle("System")
    .navigationBarTitleDisplayMode(.inline)
    .alert("Turn off \(risky?.title ?? "")?", isPresented: Binding(get: { risky != nil }, set: { if !$0 { risky = nil } }), presenting: risky) { setting in
      Button("Turn Off", role: .destructive) { change(setting, to: false) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("Once the TV is off, Serra may not reach it or switch it back on. You may need its own remote.")
    }
  }

  private func has(_ setting: Setting) -> Bool { store.stats[setting.rawValue].bool != nil }
  private func isOn(_ setting: Setting) -> Bool { store.reading(setting.rawValue, store.stats[setting.rawValue]).isTrue }
  private func change(_ setting: Setting, to on: Bool) { store.run(setting.rawValue, .bool(on), hold: setting.rawValue) }

  @ViewBuilder private func guarded(_ setting: Setting, _ detail: LocalizedStringKey) -> some View {
    if has(setting) {
      Toggle(isOn: Binding(get: { isOn(setting) }, set: { on in
        if on { change(setting, to: true) } else { risky = setting }
      })) {
        Text(setting.title)
        Text(detail)
      }
    }
  }

  /// LG fixes the length at five hours, so only the start is chosen.
  private func nightlyHours(_ start: String) -> some View {
    let hours = (0..<24).map { ClockTime.text(hour: $0) }
    return Picker(selection: Binding(get: { start }, set: { new in
      if new != start { store.run("alwaysReadyOffStart", .string(new), hold: "alwaysReadyOffStart") }
    })) {
      ForEach(hours.contains(start) ? hours : [start] + hours, id: \.self) { from in
        Text("\(ClockTime.shown(from)) – \(ClockTime.shown(from, adding: 5))").tag(from)
      }
    } label: {
      Text("Nightly Power-Down")
      Text("The TV can’t be reached in these hours while it’s off.")
    }
    .pickerStyle(.menu)
  }
}

/// The times of day Glasshouse writes as `22:00`.
enum ClockTime {
  static func text(hour: Int, minute: Int = 0) -> String {
    (hour < 10 ? "0" : "") + String(hour) + (minute < 10 ? ":0" : ":") + String(minute)
  }

  static func date(_ text: String) -> Date? {
    let parts = text.split(separator: ":").compactMap { Int($0) }
    guard parts.count == 2 else { return nil }
    // A day without a clock change, so every time exists on it.
    return Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: parts[0], minute: parts[1]))
  }

  static func text(_ date: Date) -> String {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    return text(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
  }

  static func shown(_ text: String, adding hours: Double = 0) -> String {
    date(text)?.addingTimeInterval(hours * 3600).formatted(date: .omitted, time: .shortened) ?? text
  }
}

private func length(minutes: Int) -> String {
  Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
}

/// Switches the TV off when its remote hasn't been used for a while.
struct IdleOffView: View {
  @Environment(TVStore.self) private var store
  @State private var answer: JSON?

  var body: some View {
    TVPage(title: "Remote Not Used", tab: "advanced", path: "/api/idlepoweroff", answer: $answer) { idle in
      let minutes = idle["minutes"].int ?? 0
      let choices = idle["choices"].array.compactMap(\.int)
      Form {
        Group {
          Section {
            Picker("Switch Off After", selection: Binding(get: { minutes }, set: { if $0 != minutes { save("minutes", .number(Double($0))) } })) {
              Text("Never").tag(0)
              ForEach(Set(choices + [minutes]).subtracting([0]).sorted(), id: \.self) { Text(length(minutes: $0)).tag($0) }
            }
            .pickerStyle(.menu)
          } footer: {
            VStack(alignment: .leading, spacing: 6) {
              Text("For when someone falls asleep or goes out with the TV on. It warns a minute before, and any button on the remote keeps it on. Using Serra counts too.")
              if idle["supported"].bool == false {
                Text("This TV’s remote can’t be read, so Glasshouse can’t tell when it’s in use.")
              } else if idle["allowPower"].bool == false {
                PowerNote()
              }
            }
          }
          if minutes > 0 {
            Section {
              toggle("Volume Buttons Count", "When off, changing the volume doesn’t keep the TV on.", "volumeCounts", idle)
              toggle("Stay On in Game Mode", "A console’s controller presses nothing on the TV.", "skipGame", idle)
            }
          }
        }
        .disabled(!store.canPower || !idle["writable"].isTrue || idle["supported"].bool == false || idle["allowPower"].bool == false)
      }
    }
  }

  @ViewBuilder private func toggle(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, _ key: String, _ idle: JSON) -> some View {
    if let on = idle[key].bool {
      Toggle(isOn: Binding(get: { on }, set: { save(key, .bool($0)) })) {
        Text(title)
        Text(detail)
      }
    }
  }

  private func save(_ key: String, _ value: JSON) {
    let old = answer
    answer?[key] = value
    Task {
      do { answer = try await store.client?.post("/api/idlepoweroff", .object([key: value])) ?? old }
      catch {
        answer = old
        store.failure = error.localizedDescription
      }
    }
  }
}

private struct PowerNote: View {
  var body: some View {
    Text("Power actions are turned off in Glasshouse’s settings, so the TV can’t be switched off.")
  }
}

/// A daily limit, a bedtime and limits for single apps and inputs.
struct ScreenTimeView: View {
  @Environment(TVStore.self) private var store
  @State private var answer: JSON?
  /// The bedtime being picked, sent once the pickers rest.
  @State private var bedtime: [String: String] = [:]
  @State private var saving: Task<Void, Never>?

  var body: some View {
    TVPage(title: "Screen Time Limits", tab: "advanced", path: "/api/screentime", answer: $answer) { status in
      let settings = status["settings"]
      let isOn = settings["enabled"].isTrue
      Form {
        Group {
          Section {
            Toggle("Limit Screen Time", isOn: Binding(get: { isOn }, set: { save(["enabled": .bool($0)]) }))
              .disabled(!isOn && !status["historyOn"].isTrue)
            if let watched = status["watchedToday"].int {
              LabeledContent("Today So Far", value: length(minutes: watched / 60))
            }
          } footer: {
            VStack(alignment: .leading, spacing: 6) {
              Text("The TV warns five minutes before a limit, and acts a minute after it’s reached.")
              if !status["historyOn"].isTrue {
                Text("It counts with Watch Time, which is off. Turn it on in Status, under Charts and History.")
              } else if isOn, !status["clockSet"].isTrue {
                Text("The TV’s clock isn’t set yet. The limits apply once it is.")
              }
              if status["allowPower"].bool == false, settings["action"] == "off" || settings["appAction"] == "off" { PowerNote() }
            }
          }
          if isOn {
            tvLimits(settings)
            appLimits(settings, status)
          }
        }
        .disabled(!store.canControl || !status["writable"].isTrue)
      }
    }
  }

  @ViewBuilder private func tvLimits(_ settings: JSON) -> some View {
    let daily = settings["dailyMinutes"].int ?? 0
    let from = bedtime["bedtimeStart"] ?? settings["bedtimeStart"].string
    let to = bedtime["bedtimeEnd"] ?? settings["bedtimeEnd"].string
    Section("Whole TV") {
      Picker("Daily Limit", selection: Binding(get: { daily }, set: { if $0 != daily { save(["dailyMinutes": .number(Double($0))]) } })) {
        Text("No Limit").tag(0)
        ForEach(Set([30, 60, 90, 120, 180, 240, 300, 360, 480, daily]).subtracting([0]).sorted(), id: \.self) {
          Text(length(minutes: $0)).tag($0)
        }
      }
      .pickerStyle(.menu)
      Toggle("Bedtime", isOn: Binding(get: { from != nil || to != nil }, set: { on in
        saving?.cancel()
        bedtime = [:]
        save(on ? ["bedtimeStart": "22:00", "bedtimeEnd": "07:00"] : ["bedtimeStart": "", "bedtimeEnd": ""])
      }))
      if from != nil || to != nil {
        time("From", "bedtimeStart", from ?? "22:00")
        time("To", "bedtimeEnd", to ?? "07:00")
      }
      if daily > 0 || (from != nil && to != nil) {
        actions("Then", "action", ["off", "screenOff", "warn"], settings)
      }
    }
  }

  @ViewBuilder private func appLimits(_ settings: JSON, _ status: JSON) -> some View {
    let limits = settings["apps"].fields.compactMapValues(\.int)
    let choices = status["choices"].array
    let names = Dictionary(choices.compactMap { choice in choice["key"].string.map { ($0, choice["title"].string ?? $0) } },
                           uniquingKeysWith: { first, _ in first })
    let limited = limits.keys.sorted { (names[$0] ?? $0).localizedStandardCompare(names[$1] ?? $1) == .orderedAscending }
    let free = names.keys.filter { limits[$0] == nil }.sorted { names[$0]!.localizedStandardCompare(names[$1]!) == .orderedAscending }
    Section {
      ForEach(limited, id: \.self) { key in
        let minutes = limits[key] ?? 60
        let used = choices.first { $0["key"].string == key }?["today"].int
        Picker(selection: Binding(get: { minutes }, set: { new in
          if new != minutes { setLimits(limits.merging([key: new]) { $1 }) }
        })) {
          ForEach(Set([15, 30, 45, 60, 90, 120, 180, 240, minutes]).sorted(), id: \.self) { Text(length(minutes: $0)).tag($0) }
        } label: {
          Text(names[key] ?? key)
          if let used { Text("\(length(minutes: used / 60)) today") }
        }
        .pickerStyle(.menu)
        .swipeActions {
          Button("Remove", systemImage: "trash", role: .destructive) { setLimits(limits.filter { $0.key != key }) }
        }
        .accessibilityAction(named: "Remove") { setLimits(limits.filter { $0.key != key }) }
      }
      if !free.isEmpty {
        Menu("Add a Limit", systemImage: "plus") {
          ForEach(free, id: \.self) { key in
            Button(names[key] ?? key) { setLimits(limits.merging([key: 60]) { $1 }) }
          }
        }
      }
      if !limits.isEmpty {
        actions("Then", "appAction", status["homeApp"].isTrue ? ["home", "off", "screenOff", "warn"] : ["off", "screenOff", "warn"], settings)
      }
    } header: {
      Text("Apps and Inputs")
    } footer: {
      if !limits.isEmpty { Text("Swipe left on a limit to remove it.") }
    }
  }

  private func time(_ title: LocalizedStringKey, _ key: String, _ value: String) -> some View {
    DatePicker(title, selection: Binding(get: { ClockTime.date(value) ?? .now }, set: { date in
      bedtime[key] = ClockTime.text(date)
      saving?.cancel()
      // For the TV it was picked on, even if another is chosen meanwhile.
      let client = store.client, picked = bedtime
      saving = Task {
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled else { return }
        save(picked.mapValues { .string($0) }, to: client)
      }
    }), displayedComponents: .hourAndMinute)
  }

  private func actions(_ title: LocalizedStringKey, _ key: String, _ choices: [String], _ settings: JSON) -> some View {
    let current = settings[key].string ?? ""
    return Picker(title, selection: Binding(get: { current }, set: { if $0 != current { save([key: .string($0)]) } })) {
      ForEach(choices, id: \.self) { Text(Self.action($0)).tag($0) }
    }
    .pickerStyle(.menu)
  }

  private static func action(_ name: String) -> LocalizedStringKey {
    switch name {
    case "off": "Switch the TV Off"
    case "screenOff": "Turn the Screen Off"
    case "home": "Go to Home"
    default: "Only Warn"
    }
  }

  private func setLimits(_ limits: [String: Int]) { save(["apps": .object(limits.mapValues { .number(Double($0)) })]) }

  private func save(_ patch: [String: JSON]) { save(patch, to: store.client) }

  private func save(_ patch: [String: JSON], to client: TVClient?) {
    let old = answer
    for (key, value) in patch { answer?["settings"][key] = value }
    Task {
      do { answer = try await client?.post("/api/screentime", .object(patch)) ?? old }
      catch {
        answer = old
        store.failure = error.localizedDescription
      }
      // Unless picked again meanwhile, and waiting to be sent.
      if patch.allSatisfy({ bedtime[$0.key].map(JSON.string) == $0.value }) { bedtime = [:] }
    }
  }
}
