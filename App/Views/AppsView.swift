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
  /// Scrolls the tiles while one is dragged near an edge.
  @State private var scrolling = EdgeScrolling()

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
        // A search looks in the folder too.
        AppsSection(apps: search.isEmpty ? store.rowApps : matching(store.apps), folder: search.isEmpty ? store.folderApps : [],
                    running: running, open: open, close: close)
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
        ArrangedSection(title: "Inputs", items: layout.inputs, scrolling: scrolling)
        ArrangedSection(title: "Apps", items: layout.apps, scrolling: scrolling)
        ArrangedSection(title: "More Apps", items: layout.folder, scrolling: scrolling)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(20)
      .disabled(isSaving)
    }
    .edgeScrolling(scrolling)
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
          if new.folder != new.oldFolder { apps = apps.rearranged(as: new.folder.map(\.id)) }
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
  var folder: [TVStore.AppItem]
  let oldInputs: [TVStore.AppItem]
  let oldApps: [TVStore.AppItem]
  let oldFolder: [TVStore.AppItem]

  @MainActor init(_ store: TVStore) {
    inputs = store.inputs
    apps = store.rowApps
    folder = store.folderApps
    oldInputs = inputs
    oldApps = apps
    oldFolder = folder
  }

  /// Takes another order. What it lacks goes after, as it was.
  mutating func follow(_ order: [String]) {
    func followed(_ items: [TVStore.AppItem]) -> [TVStore.AppItem] {
      order.compactMap { id in items.first { $0.id == id } } + items.filter { !order.contains($0.id) }
    }
    inputs = followed(inputs)
    apps = followed(apps)
    folder = followed(folder)
  }
}

/// A titled grid of tiles to drag into another order.
///
/// The system's drag and drop shrinks what is dropped to nothing before its
/// tile is back. Here the tile follows the finger, then settles in its place.
private struct ArrangedSection: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isEnabled) private var isEnabled
  let title: LocalizedStringKey
  @Binding var items: [TVStore.AppItem]
  let scrolling: EdgeScrolling
  @State private var drag: TileDrag?
  /// Where the tiles are in the grid.
  @State private var frames: [String: CGRect] = [:]
  @Namespace private var space

  var body: some View {
    if !items.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
        grid
      }
      // The dragged tile stays above the other section.
      .zIndex(drag == nil ? 0 : 1)
      .sensoryFeedback(trigger: drag?.id) { _, new in new == nil ? nil : .impact(weight: .medium) }
      .onDisappear { scrolling.stop() }
    }
  }

  private var grid: some View {
    TileGrid {
      ForEach(items) { item in
        tile(item)
          .opacity(drag?.item.id == item.id ? 0 : 1)
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { frame in
            frames[item.id] = frame
            if drag?.item.id == item.id { drag?.frame = frame }
          }
          .onDisappear { frames[item.id] = nil }
      }
    }
    .animation(reduceMotion ? nil : .spring, value: items.map(\.id))
    .overlay(alignment: .topLeading) { draggedTile }
    .coordinateSpace(.named(space))
    // It moves under a still finger as the page scrolls.
    .onGeometryChange(for: CGPoint?.self) { [isDragging = drag != nil] in
      isDragging ? $0.frame(in: .global).origin : nil
    } action: { origin in
      guard let origin else { return }
      drag?.origin = origin
      rearrange()
    }
    .gesture(HoldAndDrag(began: pickUp, moved: follow, ended: drop))
  }

  @ViewBuilder private var draggedTile: some View {
    if let drag {
      let frame = drag.frame
      AppTile(item: drag.item)
        // The tile's own fill lets what is below show through.
        .background(Color(.systemBackground), in: .rect(cornerRadius: Metrics.corner))
        .compositingGroup()
        .shadow(color: .black.opacity(drag.isLifted ? 0.2 : 0), radius: 12, y: 4)
        .frame(width: frame.width, height: frame.height)
        .scaleEffect(drag.isLifted && !reduceMotion ? 1.06 : 1)
        .position(drag.isDropped ? CGPoint(x: frame.midX, y: frame.midY) : drag.center)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .id(drag.id)
        .onAppear { withAnimation(.spring(duration: 0.25)) { self.drag?.isLifted = true } }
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

  // MARK: Dragging

  private func pickUp(at point: CGPoint, onScreen finger: CGPoint) {
    guard isEnabled, let item = items.first(where: { frames[$0.id]?.contains(point) == true }), let frame = frames[item.id] else { return }
    drag = TileDrag(item: item, frame: frame, grip: CGSize(width: point.x - frame.midX, height: point.y - frame.midY),
                    finger: finger, origin: CGPoint(x: finger.x - point.x, y: finger.y - point.y))
  }

  private func follow(_ finger: CGPoint) {
    guard drag?.isDropped == false else { return }
    drag?.finger = finger
    scrolling.follow(finger)
    rearrange()
  }

  /// Gives the dragged tile the place it is nearest to.
  private func rearrange() {
    guard let drag, !drag.isDropped, let from = items.firstIndex(where: { $0.id == drag.item.id }) else { return }
    func distance(_ item: TVStore.AppItem) -> CGFloat {
      guard let frame = item.id == drag.item.id ? drag.frame : frames[item.id] else { return .infinity }
      return hypot(frame.midX - drag.center.x, frame.midY - drag.center.y)
    }
    guard let to = items.indices.min(by: { distance(items[$0]) < distance(items[$1]) }), to != from,
          distance(items[to]) < .infinity else { return }
    if let place = frames[items[to].id] { self.drag?.frame = place }
    items.insert(items.remove(at: from), at: to)
  }

  private func drop() {
    scrolling.stop()
    guard let id = drag?.id else { return }
    withAnimation(reduceMotion ? nil : .spring(duration: 0.3)) {
      drag?.isDropped = true
      drag?.isLifted = false
    } completion: {
      // Another tile may have been picked up meanwhile.
      if drag?.id == id { drag = nil }
    }
  }
}

/// A tile held by a finger, until it has settled in its place.
private struct TileDrag {
  let id = UUID()
  let item: TVStore.AppItem
  /// Its place in the grid, the last one known: the grid drops the tile's own
  /// cell once the page has scrolled far from it.
  var frame: CGRect
  /// From the tile's center to the finger.
  let grip: CGSize
  /// On the screen, as is the grid's origin.
  var finger: CGPoint
  var origin: CGPoint
  var isLifted = false
  var isDropped = false

  /// In the grid.
  var center: CGPoint { CGPoint(x: finger.x - origin.x - grip.width, y: finger.y - origin.y - grip.height) }
}

/// Touch and hold, then drag. A swipe still scrolls.
private struct HoldAndDrag: UIGestureRecognizerRepresentable {
  let began: (_ point: CGPoint, _ onScreen: CGPoint) -> Void
  let moved: (_ onScreen: CGPoint) -> Void
  let ended: () -> Void

  func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
    let recognizer = UILongPressGestureRecognizer()
    recognizer.minimumPressDuration = 0.3
    return recognizer
  }

  func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
    switch recognizer.state {
    case .began: began(context.converter.localLocation, context.converter.location(in: .global))
    case .changed: moved(context.converter.location(in: .global))
    case .ended, .cancelled, .failed: ended()
    default: break
    }
  }
}

/// Scrolls a page while something is dragged near its top or bottom.
@MainActor @Observable private final class EdgeScrolling {
  var position = ScrollPosition()
  /// What the page shows, on the screen and clear of the bars.
  @ObservationIgnored var visible = CGRect.zero
  /// How far it is scrolled, and can be.
  @ObservationIgnored var offset: CGFloat = 0
  @ObservationIgnored var end: CGFloat = 0
  /// Points per second.
  @ObservationIgnored private var speed: CGFloat = 0
  @ObservationIgnored private var task: Task<Void, Never>?

  func follow(_ finger: CGPoint) {
    let edge: CGFloat = 70, fastest: CGFloat = 700
    let above = visible.minY + edge - finger.y, below = finger.y - (visible.maxY - edge)
    speed = above > 0 ? -min(above / edge, 1) * fastest : below > 0 ? min(below / edge, 1) * fastest : 0
    if speed == 0 { stop() } else if task == nil { start() }
  }

  func stop() {
    task?.cancel()
    task = nil
  }

  private func start() {
    task = Task {
      var target = offset
      var last = ContinuousClock.now
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(8))
        guard !Task.isCancelled else { return }
        let now = ContinuousClock.now
        target = min(max(target + speed * CGFloat(last.duration(to: now) / .seconds(1)), 0), max(end, 0))
        last = now
        if target != offset { position.scrollTo(y: target) }
      }
    }
  }
}

private extension View {
  func edgeScrolling(_ scrolling: EdgeScrolling) -> some View {
    @Bindable var scrolling = scrolling
    return scrollPosition($scrolling.position)
      .onScrollGeometryChange(for: [CGFloat].self) { page in
        let insets = page.contentInsets
        return [page.contentOffset.y + insets.top, page.contentSize.height + insets.top + insets.bottom - page.containerSize.height]
      } action: { _, new in
        scrolling.offset = new[0]
        scrolling.end = new[1]
      }
      // Its frame leaves out the bars, which are safe area.
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { scrolling.visible = $0 }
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

/// The apps, with those in Glasshouse Home's More apps folder behind a tile at
/// the end, as on the TV.
struct AppsSection: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(TVStore.self) private var store
  let apps: [TVStore.AppItem]
  let folder: [TVStore.AppItem]
  var running: Set<String> = []
  let open: (TVStore.AppItem) -> Void
  /// None where apps can't be closed.
  var close: ((TVStore.AppItem) -> Void)?
  @State private var isFolderOpen = false

  var body: some View {
    if !apps.isEmpty || !folder.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Text("Apps").font(.title3.bold()).accessibilityAddTraits(.isHeader)
        TileGrid {
          ForEach(apps) { tile($0, open: open) }
          if !folder.isEmpty { folderTile }
        }
        .animation(reduceMotion ? nil : .spring, value: apps.map(\.id))
      }
      .sheet(isPresented: $isFolderOpen) { openFolder }
      .onChange(of: store.selectedID) { isFolderOpen = false }
      .onChange(of: folder.isEmpty) { if folder.isEmpty { isFolderOpen = false } }
    }
  }

  private var folderTile: some View {
    let isOn = folder.contains(where: store.isShowing)
    return Button { isFolderOpen = true } label: {
      TileFace(title: Text("More Apps"), isOn: isOn) {
        LazyVGrid(columns: [GridItem(.fixed(19), spacing: 4), GridItem(.fixed(19))], spacing: 4) {
          ForEach(folder.prefix(4)) { AppIcon(app: $0, corner: 5, font: .caption2.bold()).frame(width: 19, height: 19) }
        }
        .padding(5)
        .frame(width: 52, height: 52, alignment: .topLeading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 12))
      }
    }
    .buttonStyle(PressedStyle())
    .accessibilityLabel("More Apps")
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }

  private var openFolder: some View {
    NavigationStack {
      ScrollView {
        TileGrid {
          ForEach(folder) { app in
            tile(app) {
              isFolderOpen = false
              open($0)
            }
          }
        }
        .padding(20)
        .disabled(!store.canControl)
      }
      .navigationTitle("More Apps")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { isFolderOpen = false }
        }
      }
    }
    .presentationDetents([.medium, .large])
  }

  @ViewBuilder private func tile(_ app: TVStore.AppItem, open: @escaping (TVStore.AppItem) -> Void) -> some View {
    let isRunning = running.contains(app.id)
    let tile = AppTile(item: app, isRunning: isRunning) { open(app) }
    if let close {
      tile.contextMenu {
        Button("Open", systemImage: "play.fill") { open(app) }
        if isRunning { Button("Close App", systemImage: "xmark") { close(app) } }
      }
    } else {
      tile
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
        .accessibilityValue(item.isUnused ? Text("Nothing connected") : !isOn && isRunning ? Text("In memory") : Text(verbatim: ""))
    } else {
      tile(isOn)
    }
  }

  private func tile(_ isOn: Bool) -> some View {
    TileFace(title: Text(item.title), isOn: isOn, isRunning: isRunning) { icon }
  }

  @ViewBuilder private var icon: some View {
    if item.input == nil {
      AppIcon(app: item)
    } else {
      TVImage(address: item.picture, corner: 12) {
        Image(systemName: item.id == "tv" ? "antenna.radiowaves.left.and.right" : item.isUnused ? "cable.connector.slash" : "cable.connector")
          .font(.title2).foregroundStyle(.tint)
      }
    }
  }
}

/// What every tile looks like.
private struct TileFace<Icon: View>: View {
  let title: Text
  let isOn: Bool
  var isRunning = false
  @ViewBuilder var icon: Icon

  var body: some View {
    VStack(spacing: 8) {
      icon.frame(width: 52, height: 52)
      title.font(.footnote.weight(.medium)).lineLimit(2, reservesSpace: true).multilineTextAlignment(.center)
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
}

/// An app's icon from the TV, or its initial where the TV has none.
private struct AppIcon: View {
  let app: TVStore.AppItem
  var corner: CGFloat = 12
  var font = Font.title2.bold()

  var body: some View {
    TVImage(address: app.icon, corner: corner) {
      RoundedRectangle(cornerRadius: corner).fill(.tint.opacity(0.18))
        .overlay { Text(app.title.prefix(1).uppercased()).font(font).foregroundStyle(.tint) }
    }
  }
}
