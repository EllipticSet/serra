import SwiftUI

struct PrivacyView: View {
  @Environment(TVStore.self) private var store
  @State private var privacy: JSON?
  @State private var problem: String?
  @State private var isBusy = false

  var body: some View {
    List {
      if let privacy {
        let open = privacy["simple"]["total"].int ?? 0
        Section {
          Label {
            Text(open == 0 ? "Everything here is off" : "Still on: \(open)").font(.headline)
          } icon: {
            Image(systemName: open == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
              .foregroundStyle(open == 0 ? .green : .orange)
          }
          if open > 0 {
            Button { change { try await $0.control("privacyAllOff", timeout: 90) } } label: {
              HStack {
                Text("Turn Everything Off")
                if isBusy { Spacer(); ProgressView() }
              }
            }
          }
        }
        ForEach(privacy["simple"]["areas"].array, id: \.self) { area in
          Section {
            if area["items"].array.isEmpty {
              Label("Off", systemImage: "checkmark").foregroundStyle(.secondary)
            }
            ForEach(area["items"].array, id: \.self) { item in
              HStack {
                Text(item["label"].string ?? "")
                Spacer()
                Button("Turn Off") { turnOff(item) }.buttonStyle(.bordered)
              }
            }
          } header: {
            Text(area["name"].string ?? "")
          } footer: {
            Text(area["detail"].string ?? "")
          }
        }
        Section {
          let mode = privacy["adblock"]["mode"].string ?? "off"
          Picker("Block servers", selection: Binding(get: { mode }, set: { new in
            change { try await $0.control("setAdBlock", .string(new), timeout: 30) }
          })) {
            Text("Off").tag("off")
            Text("Ads and tracking").tag("ads")
            Text("All of LG’s servers").tag("full")
          }
        } footer: {
          Text("Blocking all of LG’s servers also stops its app store and updates.")
        }
      }
    }
    .disabled(isBusy || !store.canControl)
    .overlay {
      if privacy == nil {
        if let problem { ContentUnavailableView("Couldn’t Load Privacy", systemImage: "hand.raised.fill", description: Text(problem)) }
        else { ProgressView() }
      }
    }
    .navigationTitle("Privacy")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      NavigationLink { DashboardView(tab: "privacy", title: "Privacy") } label: { Label("All Privacy Settings", systemImage: "safari") }
    }
    .refreshable { await load() }
    .task { await load() }
  }

  private func turnOff(_ item: JSON) {
    change { client in
      if let service = item["service"].string {
        try await client.post("/api/services/toggle", ["id": .string(service), "disabled": true])
      } else if let action = item["action"].string {
        try await client.control(action, item["value"], timeout: 30)
      }
    }
  }

  private func change(_ work: @escaping (TVClient) async throws -> Void) {
    guard let client = store.client else { return }
    isBusy = true
    Task {
      do { try await work(client) } catch { store.failure = error.localizedDescription }
      await load()
      isBusy = false
    }
  }

  private func load() async {
    do { privacy = try await store.client?.get("/api/privacy", timeout: 25) }
    catch is CancellationError {}
    catch { problem = error.localizedDescription }
  }
}

struct OLEDCareView: View {
  @Environment(TVStore.self) private var store
  @State private var isScheduling = false

  var body: some View {
    let oled = store.stats["oled"], picture = store.stats["picture"]
    Form {
      Section {
        Toggle("Screen shift", isOn: Binding(
          get: {
            let state = store.reading("screenShift", oled["screen_shift"].isNull ? picture["screenShift"] : oled["screen_shift"])
            return state.isTrue || state == "on"
          },
          set: { store.run("screenShift", .bool($0), hold: "screenShift") }))
        Picker("Logo dimming", selection: Binding(
          get: { store.reading("logoDimming", oled["logo_dimming"].isNull ? picture["logoLuminanceAdjust"] : oled["logo_dimming"]).string ?? "off" },
          set: { store.run("logoDimming", .string($0), hold: "logoDimming") })) {
          Text("Off").tag("off")
          Text("Light").tag("light")
          Text("High").tag("strong")
        }
      } footer: {
        Text("Both protect the panel from burn-in: one moves the picture slightly, the other dims parts that never change.")
      }
      Section {
        let isScheduled = oled["refresher_status"].string == "Scheduled"
        LabeledContent("Status", value: isScheduled ? String(localized: "Runs at the next standby") : String(localized: "Not scheduled"))
        if isScheduled {
          Button("Cancel Pixel Refresher") { act("refresherCancel") }
        } else {
          Button("Run Pixel Refresher…") { isScheduling = true }
            .alert("Run the Pixel Refresher?", isPresented: $isScheduling) {
              Button("Run at Next Standby") { act("refresherSchedule") }
              Button("Cancel", role: .cancel) {}
            } message: {
              Text("It takes about an hour once the TV is off, and wears the panel a little. Use it only for marks that stay on screen.")
            }
        }
      } header: {
        Text("Pixel Refresher")
      }
      Section {
        NavigationLink { DashboardView(tab: "oledcare", title: "OLED Care") } label: { Label("All OLED Settings", systemImage: "safari") }
      }
    }
    .disabled(!store.canControl)
    .navigationTitle("OLED Care")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func act(_ action: String) {
    Task {
      await store.send(action)
      await store.refresh()
    }
  }
}

struct ScreenSaverView: View {
  @Environment(TVStore.self) private var store
  @State private var savers: JSON?
  @State private var problem: String?
  @State private var isBusy = false

  var body: some View {
    List {
      if let savers {
        Section {
          Button(store.stats["screenSaver"].isTrue ? "Dismiss Screen Saver" : "Start Screen Saver", systemImage: "play.fill") {
            store.run("screensaver")
          }
        } footer: {
          Text("The TV shows it over apps, not over HDMI or live TV.")
        }
        Section {
          ForEach(savers["modes"].array.filter { $0["available"].bool != false }, id: \.self) { mode in
            let isOn = mode["id"] == savers["current"]
            Button { choose(mode) } label: {
              HStack {
                Text(mode["label"].string ?? mode["id"].string ?? "")
                Spacer()
                if isOn { Image(systemName: "checkmark").foregroundStyle(.tint) }
              }
              .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
          }
        }
        Section {
          NavigationLink { DashboardView(tab: "screensaver", title: "Screen Saver") } label: { Label("Previews and Options", systemImage: "safari") }
        }
      }
    }
    .disabled(isBusy || !store.canControl)
    .overlay {
      if savers == nil {
        if let problem { ContentUnavailableView("Couldn’t Load Screen Savers", systemImage: "moon.zzz.fill", description: Text(problem)) }
        else { ProgressView() }
      } else if isBusy {
        ProgressView()
      }
    }
    .navigationTitle("Screen Saver")
    .navigationBarTitleDisplayMode(.inline)
    .task { await load() }
  }

  private func choose(_ mode: JSON) {
    isBusy = true
    Task {
      do { try await store.client?.control("screensaverMode", ["mode": mode["id"]], timeout: 45) }
      catch { store.failure = error.localizedDescription }
      await load()
      isBusy = false
    }
  }

  private func load() async {
    do { savers = try await store.client?.get("/api/screensaver", timeout: 15) }
    catch is CancellationError {}
    catch { problem = error.localizedDescription }
  }
}

struct UpdateView: View {
  @Environment(TVStore.self) private var store
  @State private var update: JSON?
  @State private var isBusy = false
  @State private var isInstalling = false
  @State private var note: String?

  var body: some View {
    Form {
      Section {
        LabeledContent("Installed", value: update?["installed"].string ?? store.caps["version"].string ?? "–")
        if let latest = update?["latest"].string { LabeledContent("Latest", value: latest) }
        if update?["available"].isTrue == true {
          Button("Install Update…") { isInstalling = true }
            .alert("Install the update?", isPresented: $isInstalling) {
              Button("Install") { install() }
              Button("Cancel", role: .cancel) {}
            } message: {
              Text("Glasshouse restarts and is away for a moment. The TV stays on.")
            }
        }
        Button { check() } label: {
          HStack {
            Text("Check for Updates")
            if isBusy { Spacer(); ProgressView() }
          }
        }
      } footer: {
        if let note { Text(note) } else { Text("The TV asks GitHub for the latest version.") }
      }
      if let notes = update?["notes"].string, update?["available"].isTrue == true {
        Section("What’s new") { Text(notes).font(.callout) }
      }
    }
    .disabled(isBusy || !store.canControl)
    .navigationTitle("Glasshouse Update")
    .navigationBarTitleDisplayMode(.inline)
    .task { update = try? await store.client?.get("/api/update") }
  }

  private func check() {
    run { client in
      update = try await client.control("updateCheck", true, timeout: 40)
      if update?["available"].isTrue != true { note = String(localized: "You have the latest version.") }
    }
  }

  private func install() {
    run { client in
      try await client.control("update", timeout: 180)
      note = String(localized: "Installed. Glasshouse is restarting.")
      update = nil
    }
  }

  private func run(_ work: @escaping (TVClient) async throws -> Void) {
    guard let client = store.client else { return }
    isBusy = true
    note = nil
    Task {
      do { try await work(client) } catch { store.failure = error.localizedDescription }
      isBusy = false
    }
  }
}
