import SwiftUI

struct AppsView: View {
  @Environment(TVStore.self) private var store
  @State private var running: Set<String> = []
  @State private var search = ""
  @State private var launches = 0
  @State private var isClosingAll = false

  var body: some View {
    NavigationStack {
      WhenConnected {
        ScrollView {
          VStack(alignment: .leading, spacing: 28) {
            TileSection("Inputs", matching(store.inputs)) { input in
              AppTile(item: input) { open(input) }
            }
            TileSection("Apps", matching(store.apps)) { app in
              AppTile(item: app, isRunning: running.contains(app.id)) { open(app) }
                .contextMenu {
                  Button("Open", systemImage: "play.fill") { store.open(app) }
                  if running.contains(app.id) {
                    Button("Close App", systemImage: "xmark") { close(["id": .string(app.id)]) }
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
      .toolbar {
        if !running.isEmpty {
          Button("Close All Apps", systemImage: "xmark.square") { isClosingAll = true }
            .disabled(!store.canControl)
            .alert("Close all apps?", isPresented: $isClosingAll) {
              Button("Close All Apps", role: .destructive) { close(["all": true]) }
              Button("Cancel", role: .cancel) {}
            }
        }
      }
      .sensoryFeedback(.impact(weight: .light), trigger: launches)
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

  private func close(_ body: JSON) {
    Task {
      do { try await store.client?.post("/api/apps/close", body) } catch { store.failure = error.localizedDescription }
      await loadRunning()
    }
  }
}

/// A titled grid of inputs or apps, or nothing where there are none.
struct TileSection<Tile: View>: View {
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
