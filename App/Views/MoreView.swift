import SwiftUI

struct MoreView: View {
  @Environment(TVStore.self) private var store
  @Environment(AppLock.self) private var lock
  /// Set from another tab to have Glasshouse Update opened here.
  @Binding var opensUpdate: Bool
  @State private var isAdding = false
  @State private var isRestarting = false
  @State private var editing: SavedTV?
  @State private var page: Page?

  private enum Page: Hashable {
    case privacy, oledCare, screenSaver, update, channels, system, inputs, ambient
    /// One of the web dashboard's own tabs.
    case dashboard(String)
  }

  /// The page open, unless the TV now in use doesn't have it.
  private var openPage: Binding<Page?> {
    Binding(get: {
      switch page {
      case .oledCare where store.isOnline && !store.isOLED, .ambient where store.isOnline && !store.hasAmbientLight: nil
      default: page
      }
    }, set: { page = $0 })
  }

  var body: some View {
    ListAndPage(page: openPage, first: store.isOnline ? .privacy : nil) { page in
      List(selection: page) {
        Section("TVs") {
          ForEach(store.tvs) { tv in
            HStack(spacing: 12) {
              Button { store.select(tv) } label: {
                HStack {
                  VStack(alignment: .leading) {
                    Text(tv.name).foregroundStyle(.primary)
                    Text(tv.isDemo ? String(localized: "A pretend TV to try the app") : tv.address)
                      .font(.subheadline).foregroundStyle(.secondary)
                  }
                  Spacer()
                  if tv.id == store.selectedID { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
                .contentShape(.rect)
              }
              .buttonStyle(.plain)
              .accessibilityAddTraits(tv.id == store.selectedID ? .isSelected : [])
              Button { editing = tv } label: {
                Image(systemName: "info.circle").font(.title3).foregroundStyle(.tint)
                  .frame(minWidth: 44, minHeight: 44)
                  .contentShape(.rect)
              }
              .buttonStyle(.plain)
              .accessibilityLabel("Edit \(tv.name)")
            }
          }
          Button("Add TV…", systemImage: "plus") { isAdding = true }
        }

        if store.isOnline {
          Section("Look After It") {
            NavigationLink(value: Page.privacy) { Label("Privacy", systemImage: "hand.raised.fill") }.id(Page.privacy)
            if store.isOLED {
              NavigationLink(value: Page.oledCare) { Label("OLED Care", systemImage: "sparkles.tv") }.id(Page.oledCare)
            }
            NavigationLink(value: Page.screenSaver) { Label("Screen Saver", systemImage: "moon.zzz.fill") }.id(Page.screenSaver)
            NavigationLink(value: Page.update) {
              LabeledContent {
                if let version = store.availableUpdate { Text(version) }
              } label: {
                Label("Glasshouse Update", systemImage: "arrow.down.circle.fill")
              }
            }
            .id(Page.update)
            Button("Restart TV…", systemImage: "arrow.clockwise", role: .destructive) { isRestarting = true }
              .listItemTint(.red)
              .disabled(!store.canPower)
              .alert("Restart the TV?", isPresented: $isRestarting) {
                Button("Restart", role: .destructive) { store.run("reboot") }
                Button("Cancel", role: .cancel) {}
              } message: {
                Text("It comes back in about a minute.")
              }
          }

          Section("Watch") {
            NavigationLink(value: Page.channels) { Label("Channels and IPTV", systemImage: "list.bullet.rectangle") }.id(Page.channels)
          }

          Section("Set Up") {
            NavigationLink(value: Page.system) { Label("System", systemImage: "gearshape.fill") }.id(Page.system)
            NavigationLink(value: Page.inputs) { Label("Inputs", systemImage: "cable.connector") }.id(Page.inputs)
            if store.hasAmbientLight {
              NavigationLink(value: Page.ambient) { Label("Ambient Light", systemImage: "lightbulb.fill") }.id(Page.ambient)
            }
          }

          Section {
            ForEach(Self.dashboard, id: \.0) { tab, title, symbol in
              NavigationLink(value: Page.dashboard(tab)) { Label(title, systemImage: symbol) }.id(Page.dashboard(tab))
            }
          } header: {
            Text("Web Dashboard")
          } footer: {
            Text("Everything else Glasshouse can do, from the TV’s own pages.")
          }
        }

        Section {
          Toggle(isOn: Binding(get: { lock.isOn }, set: { on in Task { await lock.set(on) } })) {
            Label("Require \(lock.method.name)", systemImage: lock.method.symbol)
          }
        } header: {
          Text("Security")
        } footer: {
          if let problem = lock.problem {
            Text(problem).foregroundStyle(.red)
          } else {
            Text("Asked when Serra opens, and after more than a minute away. Your iPhone’s passcode works too. The widget works without it.")
          }
        }

        Section {
          VStack(alignment: .leading, spacing: 6) {
            Label("Made possible by Glasshouse", systemImage: "heart.fill").font(.headline)
            Text("Serra wouldn’t exist without Glasshouse, the open source project by Rory Gallagher and its contributors that gives you back control of your LG TV. Thank you!")
              .font(.subheadline).foregroundStyle(.secondary)
          }
          .padding(.vertical, 4)
          .accessibilityElement(children: .combine)
          Link(destination: URL(string: "https://github.com/rorygallagher2024/glasshouse")!) {
            Label("Glasshouse on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
          }
          Link(destination: URL(string: "https://rorygallagher2024.github.io/glasshouse/")!) {
            Label("Glasshouse Guide", systemImage: "safari")
          }
        } header: {
          Text("Thanks")
        } footer: {
          Text("Serra is an independent app. It isn’t made by the Glasshouse project or by LG.")
        }

        AboutSection()
      }
      .listStyle(.insetGrouped)
      .navigationTitle("More")
    } detail: { page in
      switch page {
      case .privacy: PrivacyView()
      case .oledCare: OLEDCareView()
      case .screenSaver: ScreenSaverView()
      case .update: UpdateView()
      case .channels: ChannelsView()
      case .system: SystemView()
      case .inputs: InputsView()
      case .ambient: AmbientView()
      case .dashboard(let tab): DashboardView(tab: tab, title: Self.dashboard.first { $0.0 == tab }?.1 ?? "Web Dashboard")
      }
    }
    .onChange(of: opensUpdate, initial: true) { _, opens in
      guard opens else { return }
      page = .update
      opensUpdate = false
    }
    .sheet(isPresented: $isAdding) { AddTVView() }
    .sheet(item: $editing) { EditTVView(tv: $0) }
  }

  private static let dashboard: [(String, LocalizedStringKey, String)] = [
    ("home", "Home Screen", "house.fill"),
    ("apps", "App Installation", "square.grid.2x2.fill"),
    ("remote", "Remote Buttons", "av.remote.fill"),
    ("mqtt", "Home Assistant", "link"),
    ("server", "Server and Password", "network"),
    ("tools", "Tools", "wrench.and.screwdriver.fill"),
  ]
}

/// One TV's name, and the way to remove it.
private struct EditTVView: View {
  @Environment(TVStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  let tv: SavedTV
  @State private var name: String
  @State private var isRemoving = false

  init(tv: SavedTV) {
    self.tv = tv
    _name = State(initialValue: tv.name)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Name", text: $name)
            .submitLabel(.done)
            .onSubmit(save)
        } header: {
          Text("Name")
        } footer: {
          Text("The name changes only in Serra, not on the TV.")
        }
        if !tv.isDemo {
          Section {
            LabeledContent("Address", value: tv.address)
            LabeledContent("Access", value: access)
          } footer: {
            if access != Self.open { Text("Kept in this iPhone’s keychain, so you don’t have to enter it again.") }
          }
        }
        Section {
          Button("Remove TV…", role: .destructive) { isRemoving = true }
            .alert("Remove this TV?", isPresented: $isRemoving) {
              Button("Remove", role: .destructive) {
                store.remove(tv)
                dismiss()
              }
              Button("Cancel", role: .cancel) {}
            } message: {
              Text("Its saved token or sign-in is deleted from this iPhone too. Nothing changes on the TV.")
            }
        }
      }
      .navigationTitle("Edit TV")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", systemImage: "checkmark", action: save)
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }
  }

  private static let open = String(localized: "No sign-in needed")

  private var access: String {
    let saved = Keychain.load(tv.id)
    if saved.token != nil { return String(localized: "Token saved") }
    if saved.signInKey != nil { return String(localized: "Signed in") }
    return Self.open
  }

  private func save() {
    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    store.rename(tv, to: name)
    dismiss()
  }
}
