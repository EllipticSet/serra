import SwiftUI

/// Two views side by side or one above the other where there is room for both,
/// as on iPhone Duo's inner display, each kept clear of the fold. Elsewhere,
/// `single` holds everything.
///
/// The controls go on the trailing side, or below, nearest to the hands.
struct Halves<Controls: View, Context: View, Single: View>: View {
  @Environment(\.horizontalSizeClass) private var horizontalSize
  @Environment(\.verticalSizeClass) private var verticalSize
  @Environment(\.showsTwo) private var showsTwo
  @ViewBuilder var controls: Controls
  @ViewBuilder var context: Context
  @ViewBuilder var single: Single

  var body: some View {
    if #available(iOS 27.1, *), horizontalSize == .regular, verticalSize == .regular {
      // A split puts its primary view on the leading side, or above.
      ArrangementView { context } secondary: { controls }
        .arrangementViewStyle(.split)
        .onAppear { showsTwo.wrappedValue = true }
    } else {
      single
    }
  }
}

extension EnvironmentValues {
  /// Whether a list shares the screen with its page, where iOS draws its cards
  /// darker than the background rather than lighter.
  @Entry var isBesidePage = false
  /// Whether the tabs are in a column of their own, on the leading side.
  @Entry var hasTabColumn = false
  /// Where a screen says that it shows two views side by side, so that the
  /// tabs' column leaves them room.
  @Entry var showsTwo = Binding.constant(false)
}

/// A list and the page chosen in it: side by side where there is room for
/// both, and one at a time elsewhere. Until a page is chosen the list has all
/// the room, since what it holds may be all that's wanted. What is open stays
/// open as the space changes.
struct ListAndPage<Page: Hashable, Rows: View, Detail: View>: View {
  @Environment(\.hasTabColumn) private var hasTabColumn
  @Environment(\.showsTwo) private var showsTwo
  @Environment(\.horizontalSizeClass) private var horizontalSize
  @Binding var page: Page?
  /// Fills the other half of a partly folded display until one is chosen.
  let first: Page?
  /// Whether `first` is worth showing beside the list from the start.
  var opensFirst = false
  @ViewBuilder var list: (Binding<Page?>) -> Rows
  @ViewBuilder var detail: (Page) -> Detail
  /// The open page as the stack keeps it. It has to be the stack's own state:
  /// through a binding made on each update, going back isn't animated.
  @State private var path: [Page] = []
  /// The page last open beside the list, for the list that takes its place to
  /// start from: it is a new one, and would start from its top.
  @State private var last: Page?
  @State private var isFolded = false
  /// The pose iPhone Duo has settled in. While it opens or closes, the bars
  /// leave out the buttons of a page that appears meanwhile. So the columns
  /// wait for it to open, and the Back button for it to close.
  @State private var settled: Pose?

  private struct Pose: Equatable {
    var size: UserInterfaceSizeClass?
    var isFolded: Bool
  }

  private var pose: Pose { Pose(size: horizontalSize, isFolded: isFolded) }
  private var isSettled: Bool { settled == pose }

  var body: some View {
    let isRegular = horizontalSize == .regular && settled?.size != .compact
    let shown = page ?? (isRegular && (opensFirst || isFolded) ? first : nil)
    Group {
      if isRegular, let shown {
        split(shown)
      } else {
        // Not a split view's own single column, which leaves an empty page
        // under the open one when iPhone Duo closes.
        NavigationStack(path: $path) {
          ScrollViewReader { rows in
            list($page)
              .navigationDestination(for: Page.self) { page in
                PerTV { detail(page) }.navigationBarBackButtonHidden(!isSettled)
              }
              .onAppear {
                guard let last else { return }
                rows.scrollTo(last, anchor: .center)
                // On the way back from a page, that is still the open one here.
                if page == nil { self.last = nil }
              }
          }
        }
      }
    }
    .onChange(of: path) { _, new in
      if !isRegular { page = new.last } else if let new = new.last { page = new }
    }
    // Back at the list, which from now on keeps its own place.
    .onChange(of: page) { if page == nil, !isRegular { last = nil } }
    .onChange(of: isRegular ? nil : page, initial: true) { _, open in
      let new = open.map { [$0] } ?? []
      if path != new { path = new }
    }
    .onGeometryChange(for: Bool.self) { proxy in
      guard #available(iOS 27.1, *) else { return false }
      return !proxy.reservedRegions(kind: .division).isEmpty
    } action: { isFolded = $0 }
    .task(id: pose) {
      // The first pose isn't a change.
      if settled != nil { try? await Task.sleep(for: .seconds(0.6)) }
      if !Task.isCancelled { settled = pose }
    }
    .onChange(of: isRegular && shown != nil, initial: true) { _, isSplit in showsTwo.wrappedValue = isSplit }
  }

  private func split(_ shown: Page) -> some View {
    NavigationSplitView(columnVisibility: .constant(.all)) {
      ScrollViewReader { rows in
        list(Binding(get: { shown }, set: { page = $0 }))
          // The row just chosen, where the list had all the room before.
          .onAppear { if let page { rows.scrollTo(page, anchor: .center) } }
          .onChange(of: page, initial: true) { if let page { last = page } }
      }
      .toolbar(removing: .sidebarToggle)
      // Wide enough for its rows beside the tabs too. The fold still halves it.
      .navigationSplitViewColumnWidth(min: 200, ideal: hasTabColumn ? 290 : 236)
      .environment(\.isBesidePage, true)
    } detail: {
      NavigationStack {
        // Another page starts from its own top, whatever was open in the last.
        PerTV { detail(shown) }.id(shown)
          .toolbar {
            if !opensFirst, !isFolded {
              ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark") { page = nil }
              }
            }
          }
      }
      .navigationSplitViewColumnWidth(min: 300, ideal: 400)
    }
    .navigationSplitViewStyle(.balanced)
  }
}

/// Where the fold runs through a view, in its own coordinates.
private struct Fold: Equatable {
  /// What to keep clear: nothing while the display is flat.
  var gap: ClosedRange<CGFloat>
  /// Whether it runs from top to bottom, as in a book.
  var isUpright: Bool
  var isActive: Bool

  init?(in proxy: GeometryProxy) {
    guard #available(iOS 27.1, *),
          let region = proxy.reservedRegions(kind: .division, options: .includeInactive).first else { return nil }
    let frame = region.frame, margins = region.margins
    isActive = region.isActive
    isUpright = frame.height > frame.width
    let length = isUpright ? proxy.size.width : proxy.size.height
    let middle = isUpright ? frame.midX : frame.midY
    guard middle > 0, middle < length else { return nil }
    gap = isUpright ? (frame.minX - margins.leading)...(frame.maxX + margins.trailing)
      : (frame.minY - margins.top)...(frame.maxY + margins.bottom)
  }
}

/// The app's screens, in tabs. While iPhone Duo is fully open and wider than
/// tall they are listed in a column on the leading side: as wide as the
/// system's sidebar beside a single view, and narrow beside two. In any other
/// pose it would take room from them, so the tabs are in the system's bar.
///
/// The system's own tab sidebar has only the one width, and once hidden from a screen with a list of its own there is no way to get it back.
struct Tabs<Screen: Hashable & CaseIterable, Row: View, Content: View>: View where Screen.AllCases: RandomAccessCollection {
  @Environment(\.horizontalSizeClass) private var horizontalSize
  @Environment(\.verticalSizeClass) private var verticalSize
  @Binding var screen: Screen
  let badge: (Screen) -> Int
  @ViewBuilder var label: (Screen) -> Row
  @ViewBuilder var content: (Screen) -> Content
  @State private var isWideAndFlat = false
  /// The screens that show two views side by side.
  @State private var split: Set<Screen> = []
  @ScaledMetric(relativeTo: .body) private var narrow = 168

  var body: some View {
    let isOpen = isWideAndFlat && horizontalSize == .regular && verticalSize == .regular
    HStack(spacing: 0) {
      if isOpen {
        // The screen beside it takes its final size at once, and only the
        // column moves, over it. Resized on every frame, the screen would
        // stutter and its bar's buttons jump from one side to another.
        Color(.systemGroupedBackground).ignoresSafeArea()
          .frame(width: columnWidth)
          .overlay(alignment: .leading) {
            column.frame(width: columnWidth).animation(.spring, value: columnWidth)
          }
          .zIndex(1)
      }
      TabView(selection: $screen) {
        ForEach(Screen.allCases, id: \.self) { screen in
          Tab(value: screen) {
            content(screen)
              .toolbarVisibility(isOpen ? .hidden : .automatic, for: .tabBar)
              .environment(\.hasTabColumn, isOpen)
              .environment(\.showsTwo, Binding(get: { split.contains(screen) }, set: { isSplit in
                if isSplit { split.insert(screen) } else { split.remove(screen) }
              }))
          } label: {
            label(screen)
          }
          .badge(badge(screen))
        }
      }
    }
    .onGeometryChange(for: Bool.self) { proxy in
      guard #available(iOS 27.1, *) else { return false }
      return proxy.size.width > proxy.size.height && proxy.reservedRegions(kind: .division).isEmpty
    } action: { isWideAndFlat = $0 }
  }

  private var columnWidth: CGFloat { split.contains(screen) ? min(narrow, 260) : 280 }

  private var column: some View {
    List(selection: Binding<Screen?>(get: { screen }, set: { if let new = $0 { screen = new } })) {
      ForEach(Screen.allCases, id: \.self) { screen in
        label(screen).badge(badge(screen)).tag(screen)
          .fontWeight(screen == self.screen ? .semibold : .regular)
          .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
          .listRowSeparator(.hidden)
          .listRowBackground(Capsule().fill(screen == self.screen ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.clear)))
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .scrollBounceBehavior(.basedOnSize)
    .contentMargins(.horizontal, 10, for: .scrollContent)
    .contentMargins(.top, 24, for: .scrollContent)
    .background(Color(.systemGroupedBackground))
    .overlay(alignment: .trailing) { Divider().ignoresSafeArea() }
  }
}

/// A grid of equal tiles, the same number on each side of the fold.
struct TileGrid<Content: View>: View {
  @ViewBuilder var content: Content
  @State private var space: Space?
  private static var gap: CGFloat { 12 }
  private static var smallest: CGFloat { 100 }

  private struct Space: Equatable {
    var width: CGFloat
    var fold: Fold?
  }

  var body: some View {
    LazyVGrid(columns: columns, spacing: Self.gap) { content }
      .onGeometryChange(for: Space.self) { proxy in
        Space(width: proxy.size.width, fold: Fold(in: proxy))
      } action: { space = $0 }
  }

  private var columns: [GridItem] {
    guard let space, let fold = space.fold, fold.isUpright,
          min(fold.gap.lowerBound, space.width - fold.gap.upperBound) >= Self.smallest else {
      return [GridItem(.adaptive(minimum: Self.smallest), spacing: Self.gap, alignment: .top)]
    }
    let perSide = max(1, Int((space.width + Self.gap) / (Self.smallest + Self.gap)) / 2)
    var columns = Array(repeating: GridItem(.flexible(), spacing: Self.gap, alignment: .top), count: perSide * 2)
    if fold.isActive {
      // The outer margins stay, and the tiles make room in the middle.
      let gaps = Self.gap * CGFloat(perSide - 1)
      let side = min(fold.gap.lowerBound, space.width - fold.gap.upperBound)
      let tile = (side - gaps) / CGFloat(perSide)
      for index in columns.indices { columns[index].size = .fixed(tile) }
      columns[perSide - 1].spacing = max(Self.gap, space.width - 2 * (tile * CGFloat(perSide) + gaps))
    }
    return columns
  }
}

extension View {
  /// Moves something centered to one side of the fold while the display is
  /// partly folded: trailing, or below, where alerts go too.
  func clearOfFold() -> some View { modifier(ClearOfFold()) }
}

private struct ClearOfFold: ViewModifier {
  @State private var fold: Fold?

  func body(content: Content) -> some View {
    let start = fold.map { $0.isActive ? $0.gap.upperBound : 0 } ?? 0
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .padding(fold?.isUpright == false ? .top : .leading, start)
      .onGeometryChange(for: Fold?.self) { Fold(in: $0) } action: { fold = $0 }
      .animation(.spring, value: start)
  }
}
