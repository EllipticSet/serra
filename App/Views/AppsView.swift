import SwiftUI

struct AppsView: View {
  @Environment(TVStore.self) private var store
  @State private var running: Set<String> = []
  @State private var search = ""
  @State private var launches = 0
  @State private var editing: EditedInput?
  /// The order being changed, until it is saved or left.
  @State private var layout: Layout?
  @State private var isSaving = false

  var body: some View {
    NavigationStack {
      WhenConnected {
        if let current = layout {
          arranging(Binding(get: { layout ?? current }, set: { if layout != nil { layout = $0 } }))
        } else {
          browser
        }
      }
      .navigationTitle("Apps")
      .toolbar { toolbar }
      .onChange(of: store.selectedID) { layout = nil }
      .sensoryFeedback(.impact(weight: .light), trigger: launches)
      .sheet(item: $editing) { input in
        InputEditor(tile: input.tile, hidden: input.hidden) { await store.loadCatalogue() }
      }
    }
  }

  private var browser: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        TileSection("Inputs", matching(store.inputs)) { input in
          AppTile(item: input) { open(input) }
            .contextMenu { menu(for: input) }
        }
        TileSection("Apps", matching(store.apps)) { app in
          AppTile(item: app, isRunning: running.contains(app.id)) { open(app) }
            .contextMenu {
              Button("Open", systemImage: "play.fill") { store.open(app) }
              if running.contains(app.id) {
                Button("Close App", systemImage: "xmark") { close(app) }
              }
            }
        }
      }
      .padding(20)
      .disabled(!store.canControl)
    }
    .overlay {
      if !search.isEmpty, matching(store.inputs + store.apps).isEmpty { ContentUnavailableView.search(text: search) }
    }
    .searchable(text: $search)
    .refreshable {
      await store.loadCatalogue()
      await loadRunning()
    }
    .task(id: store.stats["app_id"].string) { await loadRunning() }
    // It may have been arranged on the TV or its dashboard meanwhile.
    .task { await store.loadCatalogue() }
  }

  @ViewBuilder private func menu(for input: TVStore.AppItem) -> some View {
    Button("Open", systemImage: "play.fill") { open(input) }
    if store.canEditInputs {
      Button("Edit Input…", systemImage: "pencil") { edit(input) }
    }
    // Among search results, the neighbors aren't the real ones.
    if store.canMoveInputs, search.isEmpty {
      Section {
        if input.id != store.inputs.first?.id {
          Button("Move Earlier", systemImage: "arrow.left") { move(input, by: -1) }
        }
        if input.id != store.inputs.last?.id {
          Button("Move Later", systemImage: "arrow.right") { move(input, by: 1) }
        }
      }
    }
  }

  /// Read again first, since it may have changed on the TV meanwhile.
  private func edit(_ input: TVStore.AppItem) {
    let tv = store.selectedID
    Task {
      do {
        let answer = try await store.catalogue()
        guard store.selectedID == tv, let tile = InputTile.all(in: answer).first(where: { $0.id == input.id }) else { return }
        editing = EditedInput(tile: tile, hidden: answer["layout"]["hidden"]["dev"].array)
      } catch { store.failure = error.localizedDescription }
    }
  }

  /// Moves an input past the one shown before or after it.
  private func move(_ input: TVStore.AppItem, by step: Int) {
    Task {
      do {
        try await store.arrange { inputs, _ in
          guard let place = inputs.firstIndex(of: input.id), inputs.indices.contains(place + step) else { return }
          inputs.swapAt(place, place + step)
        }
      } catch { store.failure = error.localizedDescription }
    }
  }

  // MARK: Arranging

  private func arranging(_ layout: Binding<Layout>) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        Text("Touch and hold a tile, then drag it. The order is kept on the TV. Glasshouse Home uses it too, but other launchers may keep their own.")
          .font(.subheadline).foregroundStyle(.secondary)
        ArrangedSection(title: "Inputs", items: layout.inputs)
        ArrangedSection(title: "Apps", items: layout.apps)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(20)
      .disabled(isSaving)
    }
  }

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    if layout != nil {
      ToolbarItem(placement: .cancellationAction) {
        Button("Cancel", systemImage: "xmark") { layout = nil }.disabled(isSaving)
      }
      ToolbarItem(placement: .primaryAction) {
        Menu("Get Layout", systemImage: "square.and.arrow.down") {
          Button("From Glasshouse Home", systemImage: "house") { getHomeLayout() }
          if !store.barOrder.isEmpty {
            Button("From Glasshouse Bar", systemImage: "dock.rectangle") { layout?.follow(store.barOrder) }
          }
        }
        .disabled(isSaving || !store.canControl)
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("Done", systemImage: "checkmark", action: save).disabled(isSaving || !store.canControl)
      }
    } else if store.canArrange, store.canControl {
      ToolbarItem(placement: .primaryAction) {
        Button("Edit") {
          search = ""
          layout = Layout(store)
        }
      }
    }
  }

  /// Starts again from the order the TV has now.
  private func getHomeLayout() {
    let tv = store.selectedID
    isSaving = true
    Task {
      do {
        try await store.arrange { _, _ in }
        if store.selectedID == tv, layout != nil { layout = Layout(store) }
      } catch { store.failure = error.localizedDescription }
      isSaving = false
    }
  }

  private func save() {
    guard let new = layout else { return }
    let tv = store.selectedID
    isSaving = true
    Task {
      do {
        try await store.arrange { inputs, apps in
          if new.inputs != new.oldInputs { inputs = inputs.rearranged(as: new.inputs.map(\.id)) }
          if new.apps != new.oldApps { apps = apps.rearranged(as: new.apps.map(\.id)) }
        }
        if store.selectedID == tv { layout = nil }
      } catch { store.failure = error.localizedDescription }
      isSaving = false
    }
  }

  private func matching(_ items: [TVStore.AppItem]) -> [TVStore.AppItem] {
    search.isEmpty ? items : items.filter { $0.title.localizedStandardContains(search) }
  }

  private func open(_ item: TVStore.AppItem) {
    launches += 1
    store.open(item)
  }

  private func loadRunning() async {
    guard let answer = try? await store.client?.get("/api/apps") else { return }
    running = Set(answer["running"].array.compactMap { $0["id"].string })
  }

  private func close(_ app: TVStore.AppItem) {
    Task {
      do { try await store.client?.post("/api/apps/close", ["id": .string(app.id)]) } catch { store.failure = error.localizedDescription }
      await loadRunning()
    }
  }
}

/// The inputs and apps while they are arranged, and as they were.
private struct Layout {
  var inputs: [TVStore.AppItem]
  var apps: [TVStore.AppItem]
  let oldInputs: [TVStore.AppItem]
  let oldApps: [TVStore.AppItem]

  @MainActor init(_ store: TVStore) {
    inputs = store.inputs
    apps = store.apps
    oldInputs = inputs
    oldApps = apps
  }

  /// Takes another order. What it lacks goes after, as it was.
  mutating func follow(_ order: [String]) {
    func followed(_ items: [TVStore.AppItem]) -> [TVStore.AppItem] {
      order.compactMap { id in items.first { $0.id == id } } + items.filter { !order.contains($0.id) }
    }
    inputs = followed(inputs)
    apps = followed(apps)
  }
}

/// A titled grid of tiles to drag into another order.
private struct ArrangedSection: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let title: LocalizedStringKey
  @Binding var items: [TVStore.AppItem]

  var body: some View {
    if !items.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
        grid.animation(reduceMotion ? nil : .spring, value: items.map(\.id))
      }
    }
  }

  @ViewBuilder private var grid: some View {
    if #available(iOS 27.0, *) {
      TileGrid {
        ForEach(items) { tile($0) }.reorderable()
      }
      .reorderContainer(for: TVStore.AppItem.self) { change in
        let moved = items.filter { change.sources.contains($0.id) }
        var others = items.filter { !change.sources.contains($0.id) }
        if case .before(let id) = change.destination.position, let place = others.firstIndex(where: { $0.id == id }) {
          others.insert(contentsOf: moved, at: place)
        } else {
          others += moved
        }
        items = others
      }
    } else {
      TileGrid {
        ForEach(items) { item in
          tile(item)
            .draggable(item.id)
            .dropDestination(for: String.self) { ids, _ in
              guard let from = items.firstIndex(where: { $0.id == ids.first }), let to = items.firstIndex(of: item) else { return false }
              items.insert(items.remove(at: from), at: to)
              return true
            }
        }
      }
    }
  }

  private func tile(_ item: TVStore.AppItem) -> some View {
    AppTile(item: item)
      .accessibilityElement(children: .combine)
      .accessibilityAction(named: "Move Earlier") { move(item, by: -1) }
      .accessibilityAction(named: "Move Later") { move(item, by: 1) }
  }

  private func move(_ item: TVStore.AppItem, by step: Int) {
    guard let place = items.firstIndex(of: item), items.indices.contains(place + step) else { return }
    items.swapAt(place, place + step)
  }
}

/// An input being edited, with the list of hidden ones it may join.
private struct EditedInput: Identifiable {
  let tile: InputTile
  let hidden: [JSON]
  var id: String { tile.id }
}

/// A titled grid of inputs or apps, or nothing where there are none.
struct TileSection<Tile: View>: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let title: LocalizedStringKey
  let items: [TVStore.AppItem]
  let tile: (TVStore.AppItem) -> Tile

  init(_ title: LocalizedStringKey, _ items: [TVStore.AppItem], @ViewBuilder tile: @escaping (TVStore.AppItem) -> Tile) {
    self.title = title
    self.items = items
    self.tile = tile
  }

  var body: some View {
    if !items.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
        TileGrid {
          ForEach(items) { tile($0) }
        }
        .animation(reduceMotion ? nil : .spring, value: items.map(\.id))
      }
    }
  }
}

/// An input or app to open, outlined while it is on screen.
struct AppTile: View {
  @Environment(TVStore.self) private var store
  let item: TVStore.AppItem
  var isRunning = false
  /// None while the tiles are arranged.
  var action: (() -> Void)?

  var body: some View {
    let isOn = store.isShowing(item)
    if let action {
      Button(action: action) { tile(isOn) }
        .buttonStyle(PressedStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityValue(!isOn && isRunning ? Text("In memory") : Text(verbatim: ""))
    } else {
      tile(isOn)
    }
  }

  private func tile(_ isOn: Bool) -> some View {
    VStack(spacing: 8) {
      icon.frame(width: 52, height: 52)
      Text(item.title).font(.footnote.weight(.medium)).lineLimit(2, reservesSpace: true).multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
    .padding(.horizontal, 8).padding(.vertical, 12)
    .background(.fill.tertiary, in: .rect(cornerRadius: Metrics.corner))
    .overlay {
      if isOn { RoundedRectangle(cornerRadius: Metrics.corner).strokeBorder(.tint, lineWidth: 2) }
    }
    .overlay(alignment: .topTrailing) {
      if !isOn, isRunning {
        Circle().fill(.tint).frame(width: 8, height: 8).padding(10)
      }
    }
    .contentShape(.rect(cornerRadius: Metrics.corner))
  }

  @ViewBuilder private var icon: some View {
    if item.input == nil {
      AppIcon(app: item)
    } else {
      TVImage(address: item.picture, corner: 12) {
        Image(systemName: item.id == "tv" ? "antenna.radiowaves.left.and.right" : "cable.connector")
          .font(.title2).foregroundStyle(.tint)
      }
    }
  }
}

/// An app's icon from the TV, or its initial where the TV has none.
private struct AppIcon: View {
  @Environment(TVStore.self) private var store
  let app: TVStore.AppItem
  @State private var image: UIImage?
  private static let cache = NSCache<NSString, UIImage>()

  var body: some View {
    Group {
      if let image {
        Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 12))
      } else {
        RoundedRectangle(cornerRadius: 12).fill(.tint.opacity(0.18))
          .overlay { Text(app.title.prefix(1).uppercased()).font(.title2.bold()).foregroundStyle(.tint) }
      }
    }
    .accessibilityHidden(true)
    .task(id: app.id) {
      guard let client = store.client, let tv = store.selectedID else { return }
      let key = "\(tv)/\(app.id)" as NSString
      if let known = Self.cache.object(forKey: key) {
        image = known
      } else if let data = await client.data("/api/apps/icon", query: ["id": app.id]), let loaded = UIImage(data: data) {
        Self.cache.setObject(loaded, forKey: key)
        image = loaded
      }
    }
  }
}
