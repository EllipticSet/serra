import SwiftUI

struct AppsView: View {
  @Environment(TVStore.self) private var store
  @State private var running: Set<String> = []
  @State private var search = ""
  @State private var launches = 0
  @State private var editing: EditedInput?

  var body: some View {
    NavigationStack {
      WhenConnected {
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
      }
      .navigationTitle("Apps")
      .sensoryFeedback(.impact(weight: .light), trigger: launches)
      .sheet(item: $editing) { input in
        InputEditor(tile: input.tile, hidden: input.hidden) { await store.loadCatalogue() }
      }
    }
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
  private func catalogue(from client: TVClient) async throws -> JSON {
    let answer = try await client.get(InputTile.path, timeout: 20)
    if answer["ok"].bool == false { throw TVError.refused(answer["error"].string) }
    return answer
  }

  private func edit(_ input: TVStore.AppItem) {
    guard let client = store.client, let tv = store.selectedID else { return }
    Task {
      do {
        let answer = try await catalogue(from: client)
        guard store.selectedID == tv, let tile = InputTile.all(in: answer).first(where: { $0.id == input.id }) else { return }
        editing = EditedInput(tile: tile, hidden: answer["layout"]["hidden"]["dev"].array)
      } catch { store.failure = error.localizedDescription }
    }
  }

  /// Moves an input past the one shown before or after it. Hidden inputs keep
  /// their places.
  private func move(_ input: TVStore.AppItem, by step: Int) {
    guard let client = store.client else { return }
    Task {
      do {
        let tiles = InputTile.all(in: try await catalogue(from: client))
        let shown = tiles.filter { !$0.isHidden && $0.device["input"].string != nil }.map(\.id)
        guard let place = shown.firstIndex(of: input.id), shown.indices.contains(place + step) else { return }
        var ids = tiles.map(\.id).filter { $0 != input.id }
        guard let neighbor = ids.firstIndex(of: shown[place + step]) else { return }
        ids.insert(input.id, at: step > 0 ? neighbor + 1 : neighbor)
        try await client.post("/api/home/layout", ["order": ["dev": .array(ids.map(JSON.string))]])
      } catch { store.failure = error.localizedDescription }
      await store.loadCatalogue()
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
  let action: () -> Void

  var body: some View {
    let isOn = store.isShowing(item)
    Button(action: action) {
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
    .buttonStyle(PressedStyle())
    .accessibilityAddTraits(isOn ? .isSelected : [])
    .accessibilityValue(!isOn && isRunning ? Text("In memory") : Text(verbatim: ""))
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
