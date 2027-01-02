import SwiftUI

/// The TVs the user added, and the live state of the one in use.
@MainActor @Observable
final class TVStore {
  enum Phase: Equatable {
    case connecting, online, unreachable, passwordNeeded, tokenNeeded
  }

  struct AppItem: Identifiable, Hashable {
    let id: String
    let title: String
    /// The port it is on, for an input: several devices share one behind a receiver.
    var input: String?
    /// Where the TV keeps the owner's own picture for it.
    var picture: String?
    /// Whether it is an input with nothing connected.
    var isUnused = false

    /// Where the TV has an app's icon.
    var icon: String { "/api/apps/icon?id=" + (id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id) }
  }

  private(set) var tvs: [SavedTV]
  private(set) var selectedID: UUID?
  private(set) var phase = Phase.connecting
  private(set) var stats = JSON.null
  private(set) var caps = JSON.null
  /// What the TV knows of Glasshouse's releases.
  private(set) var update = JSON.null
  /// The update being installed, if any.
  private(set) var install: GlasshouseInstall?
  private var installing: Task<Void, Never>?
  private(set) var apps: [AppItem] = []
  private(set) var inputs: [AppItem] = []
  private(set) var client: TVClient?
  private(set) var pointer: PointerLink?
  /// Goes up after each change to LG's settings, for the pages that show them to read them again.
  private(set) var settingsRevision = 0
  /// The last command the TV refused, shown as an alert.
  var failure: String?

  /// Values just set here, shown until the TV reports them: it answers a few
  /// seconds late, and a control would otherwise jump back.
  private var held: [String: (value: JSON, until: Date)] = [:]
  /// A channel number being sent, digit by digit.
  private var typing: Task<Void, Never>?
  /// When to read `update` again, and the version the TV ran at the last read.
  private var updateRead: (next: Date, version: String?)?
  /// Whether the TV has named its inputs, even if they are all hidden.
  private var hasInputs = false
  /// Whether Glasshouse keeps the order of the inputs and apps.
  private(set) var canArrange = false
  /// The apps in Glasshouse Home's More apps folder.
  private var folder: Set<String> = []
  /// The apps outside that folder and in it, both in the order of all of them.
  var rowApps: [AppItem] { apps.filter { !folder.contains($0.id) } }
  var folderApps: [AppItem] { apps.filter { folder.contains($0.id) } }
  /// The inputs and apps on Glasshouse Bar, which can have an order of its own.
  private(set) var barOrder: [String] = []
  /// Whether Glasshouse keeps the inputs' names and icons, to change them.
  private(set) var canEditInputs = false
  /// Whether their order is the user's own, not the last opened first.
  private(set) var canMoveInputs = false
  private let defaults = UserDefaults.standard

  init() {
    (tvs, selectedID) = Self.saved()
    connect()
  }

  private nonisolated static func saved() -> (tvs: [SavedTV], selectedID: UUID?) {
    let defaults = UserDefaults.standard
    let tvs = (defaults.data(forKey: "tvs")).flatMap { try? JSONDecoder().decode([SavedTV].self, from: $0) } ?? []
    let id = defaults.string(forKey: "selectedTV").flatMap(UUID.init)
    return (tvs, tvs.contains { $0.id == id } ? id : tvs.first?.id)
  }

  /// Reaches the TV in use without its live state, for the widget.
  nonisolated static func savedClient() -> TVClient? {
    let (tvs, id) = saved()
    return tvs.first { $0.id == id }.map(client)
  }

  private nonisolated static func client(for tv: SavedTV) -> TVClient {
    TVClient(host: tv.host, port: tv.port, credentials: tv.isDemo ? TVCredentials() : Keychain.load(tv.id),
             demo: tv.isDemo ? .shared : nil)
  }

  var selected: SavedTV? { tvs.first { $0.id == selectedID } }
  var isOnline: Bool { phase == .online }
  var canControl: Bool { isOnline && caps["allowControl"].bool != false }
  var canPower: Bool { canControl && caps["allowPower"].bool != false }

  // MARK: TVs

  func add(_ tv: SavedTV, credentials: TVCredentials = TVCredentials()) {
    var tv = tv
    // The same TV again, such as with a new token, takes its old entry's place.
    if let old = tvs.firstIndex(where: { $0.address == tv.address }) {
      tv.id = tvs[old].id
      tvs[old] = tv
    } else {
      tvs.append(tv)
    }
    // Added again without any, it keeps the ones it had.
    if credentials != TVCredentials() { Keychain.save(credentials, for: tv.id) }
    selectedID = tv.id
    persist()
    connect()
  }

  func select(_ tv: SavedTV) {
    guard tv.id != selectedID else { return }
    selectedID = tv.id
    persist()
    connect()
  }

  func remove(_ tv: SavedTV) {
    tvs.removeAll { $0.id == tv.id }
    Keychain.delete(tv.id)
    TVPictures.forget(tv.id)
    if selectedID == tv.id {
      selectedID = tvs.first?.id
      connect()
    }
    persist()
  }

  func rename(_ tv: SavedTV, to name: String) {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, let index = tvs.firstIndex(where: { $0.id == tv.id }) else { return }
    tvs[index].name = name
    persist()
  }

  func signIn(password: String) async throws {
    guard let client, let tv = selected else { return }
    var credentials = client.credentials
    credentials.signInKey = try await client.signIn(password: password)
    use(credentials, for: tv)
  }

  /// Keeps the token only once the TV has accepted it.
  func useToken(_ token: String) async throws {
    guard var asked = client, let tv = selected else { return }
    asked.credentials.token = token
    _ = try await asked.get("/api/caps")
    use(asked.credentials, for: tv)
  }

  private func use(_ credentials: TVCredentials, for tv: SavedTV) {
    guard tv.id == selectedID else { return }
    Keychain.save(credentials, for: tv.id)
    connect()
  }

  private func persist() {
    defaults.set(try? JSONEncoder().encode(tvs), forKey: "tvs")
    defaults.set(selectedID?.uuidString, forKey: "selectedTV")
  }

  // MARK: Live state

  /// Starts afresh with the TV in use.
  func connect() {
    pointer?.close()
    pointer = nil
    client = nil
    stats = .null
    caps = .null
    update = .null
    updateRead = nil
    installing?.cancel()
    installing = nil
    install = nil
    apps = []
    inputs = []
    canArrange = false
    folder = []
    barOrder = []
    canEditInputs = false
    canMoveInputs = false
    hasInputs = false
    held = [:]
    phase = .connecting
    guard let tv = selected else {
      WidgetRemote.show(.noTV)
      return
    }
    if WidgetState.current == .noTV { WidgetRemote.show(.ready) }
    client = Self.client(for: tv)
  }

  /// Keeps the state current while the app is in front.
  func poll() async {
    while !Task.isCancelled {
      await refresh()
      try? await Task.sleep(for: .seconds(phase == .online ? 3 : 5))
    }
  }

  func refresh() async {
    guard let client, let id = selectedID else { return }
    do {
      if caps.isNull {
        let answer = try await client.get("/api/caps")
        guard isCurrent(client, id) else { return }
        guard answer["version"].string != nil else { throw TVError.notGlasshouse }
        caps = answer
        pointer = PointerLink(client: client, usesSocket: answer["pointerTransport"].string == "websocket")
      }
      let answer = try await client.get("/api/stats", timeout: 10)
      guard isCurrent(client, id) else { return }
      stats = answer
      phase = .online
      WidgetRemote.show(isMuted ? .muted : .ready)
      // Added while locked, it only had its address for a name.
      if let tv = selected, tv.name == tv.host, let name = answer["device"]["name"].string { rename(tv, to: name) }
      if !hasInputs { await loadCatalogue() }
      if isUpdateStale { await loadUpdate() }
    } catch is CancellationError {
      return
    } catch {
      guard isCurrent(client, id) else { return }
      switch error as? TVError {
      case .passwordNeeded: phase = .passwordNeeded
      case .tokenNeeded: phase = .tokenNeeded
      default: phase = .unreachable
      }
    }
  }

  func loadCatalogue() async {
    guard let client, let id = selectedID else { return }
    let answer = try? await client.get(InputTile.path, timeout: 12)
    guard isCurrent(client, id) else { return }
    if let answer, !answer["devices"].array.isEmpty || !answer["apps"].array.isEmpty {
      show(answer)
    } else if answer != nil || !canArrange {
      // A TV without Glasshouse Home still names its inputs and apps here.
      canArrange = false
      canEditInputs = false
      canMoveInputs = false
      folder = []
      barOrder = []
      if case .object(let names) = stats["inputs"] {
        inputs = names.sorted { $0.key < $1.key }.map { AppItem(id: $0.key, title: $0.value.string ?? $0.key, input: $0.key) }
        hasInputs = !inputs.isEmpty
      }
      apps = Self.items(stats["apps"], "title").filter { app in !app.id.hasPrefix("com.webos.app.hdmi") }
    }
  }

  private static func items(_ list: JSON, _ name: String) -> [AppItem] {
    list.array.compactMap { item in
      item["id"].string.map { AppItem(id: $0, title: item[name].string ?? $0, input: item["input"].string, picture: item["picture"].string,
                                       isUnused: item["unused"].isTrue) }
    }
  }

  /// Shows the inputs and apps arranged as on the TV. One its order lacks goes
  /// last, in the TV's own.
  private func show(_ catalogue: JSON) {
    func arranged(_ items: [AppItem], _ row: String) -> [AppItem] {
      let order = catalogue["order"][row].array
      let places = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
      return items.enumerated()
        .sorted { (places[.string($0.element.id)] ?? order.count, $0.offset) < (places[.string($1.element.id)] ?? order.count, $1.offset) }
        .map(\.element)
    }
    let all = Self.items(catalogue["devices"], "name").filter { $0.input != nil }
    func shown(_ items: [AppItem], _ row: String) -> [AppItem] {
      let hidden = Set(catalogue["layout"]["hidden"][row].array)
      return arranged(items.filter { !hidden.contains(.string($0.id)) }, row)
    }
    inputs = shown(all, "dev")
    apps = shown(Self.items(catalogue["apps"], "title"), "app")
    folder = Set(catalogue["layout"]["folder"].array.compactMap(\.string))
    barOrder = catalogue["bar"].array.compactMap(\.string)
    hasInputs = !all.isEmpty
    canArrange = true
    canEditInputs = hasInputs
    canMoveInputs = hasInputs && catalogue["layout"]["sort"]["dev"] != "recent"
  }

  /// The inputs and apps as Glasshouse keeps them, or why they can't be read.
  func catalogue() async throws -> JSON {
    guard let client else { return .null }
    let answer = try await client.get(InputTile.path, timeout: 20)
    if answer["ok"].bool == false { throw TVError.refused(answer["error"].string) }
    return answer
  }

  /// Changes the order of the inputs and apps shown, starting from the one the
  /// TV has now. Glasshouse Home, and what follows its layout, share it.
  func arrange(_ change: (_ inputs: inout [String], _ apps: inout [String]) -> Void) async throws {
    guard let client, let id = selectedID else { return }
    let answer = try await catalogue()
    guard isCurrent(client, id) else { return }
    show(answer)
    var newInputs = inputs.map(\.id), newApps = apps.map(\.id)
    change(&newInputs, &newApps)
    var order: [String: JSON] = [:], sort: [String: JSON] = [:]
    for (row, shown, wanted) in [("dev", inputs, newInputs), ("app", apps, newApps)] where shown.map(\.id) != wanted {
      let known = answer["order"][row].array.compactMap(\.string)
      let full = known + shown.map(\.id).filter { !known.contains($0) }
      order[row] = .array(full.rearranged(as: wanted).map(JSON.string))
      sort[row] = "custom"
    }
    guard !order.isEmpty else { return }
    try await client.post("/api/home/layout", ["order": .object(order), "sort": .object(sort)])
    await loadCatalogue()
  }

  /// The version waiting to be installed.
  var availableUpdate: String? { isOnline && update["available"].isTrue ? update["latest"].string : nil }

  /// Whether a real TV's update waits, or nil until the TV has told.
  var hasUpdateWaiting: Bool? {
    guard let selected, !selected.isDemo else { return false }
    return isOnline && !update.isNull ? availableUpdate != nil : nil
  }

  /// A new version running means one was just installed.
  private var isUpdateStale: Bool {
    guard let updateRead else { return true }
    return updateRead.next < .now || updateRead.version != stats["tvwebVersion"].string
  }

  /// Reads what the TV already knows, without having it ask GitHub.
  func loadUpdate() async {
    guard let client, let id = selectedID else { return }
    let version = stats["tvwebVersion"].string
    // Sooner if this fails, but not at every refresh: the TV may not offer it.
    updateRead = (.now + 60, version)
    guard let answer = try? await client.get("/api/update"), isCurrent(client, id) else { return }
    updateRead = (.now + 600, version)
    update = answer
    askForUpdateIfDue()
  }

  /// By itself the TV asks GitHub about once a day. While Serra is open it
  /// asks every hour, unless its automatic check is off.
  private func askForUpdateIfDue() {
    guard let id = selectedID?.uuidString, canControl, update["autoCheck"].isTrue else { return }
    var asked = defaults.dictionary(forKey: "updateAsked") as? [String: Date] ?? [:]
    if let last = asked[id], abs(last.timeIntervalSinceNow) < 3600 { return }
    asked[id] = .now
    defaults.set(asked.filter { entry in tvs.contains { $0.id.uuidString == entry.key } }, forKey: "updateAsked")
    // Apart from the readings, which GitHub's answer would hold up.
    Task { try? await checkForUpdate() }
  }

  /// Has the TV ask GitHub for the latest release.
  func checkForUpdate() async throws {
    guard let client, let id = selectedID else { return }
    let answer = try await client.control("updateCheck", true, timeout: 40)
    if isCurrent(client, id) { update = answer }
  }

  func checkAutomatically(_ on: Bool) async throws {
    guard let client, let id = selectedID else { return }
    let answer = try await client.control("updateAutoCheck", .bool(on), timeout: 40)
    if isCurrent(client, id) { update = answer }
  }

  /// Goes on whichever page is open, until the new version answers.
  func installUpdate() {
    guard install == nil, let client, let latest = update["latest"].string else { return }
    let install = GlasshouseInstall(client: client, version: latest, from: update["installed"].string ?? caps["version"].string)
    self.install = install
    installing = Task {
      do {
        let outcome = try await install.run()
        guard !Task.isCancelled else { return }
        if case .failed(let reason) = outcome { failure = reason }
        if case .installed = outcome {
          await refresh()
          // Long enough to see the bar full.
          try await Task.sleep(for: .seconds(2))
        }
      } catch is CancellationError {
      } catch {
        if !Task.isCancelled { failure = error.localizedDescription }
      }
      // Another TV's page, or a later install, isn't this one's to change.
      guard self.install === install else { return }
      await loadUpdate()
      if self.install === install { self.install = nil }
    }
  }

  private func isCurrent(_ asked: TVClient, _ id: UUID) -> Bool {
    id == selectedID && asked.credentials == client?.credentials
  }

  // MARK: Commands

  /// Sends a command. `hold` names the reading it changes, so controls show
  /// the new value at once: `holding`, where the command carries more than it.
  @discardableResult
  func send(_ action: String, _ value: JSON = nil, hold: String? = nil, holding: JSON? = nil, quiet: Bool = false,
            timeout: TimeInterval = 15) async -> Bool {
    guard let client else { return false }
    // Even if refused, since the control has already moved.
    defer { if action == "lgSetting" || action == "pictureReset" { settingsRevision += 1 } }
    let shown = holding ?? value, isSlow = timeout > 15
    if let hold { held[hold] = (shown, .now + (isSlow ? timeout : 6)) }
    do {
      try await client.control(action, value, timeout: timeout)
      // A slow command's reading is as late again once it is done.
      if isSlow, let hold, held[hold]?.value == shown { held[hold] = (shown, .now + 6) }
      if hold == "muted" { WidgetRemote.show(value.isTrue ? .muted : .ready) }
      return true
    } catch is CancellationError {
      return false
    } catch {
      if let hold { held[hold] = nil }
      if !quiet { failure = error.localizedDescription }
      return false
    }
  }

  func run(_ action: String, _ value: JSON = nil, hold: String? = nil, quiet: Bool = false, timeout: TimeInterval = 15) {
    Task { await send(action, value, hold: hold, quiet: quiet, timeout: timeout) }
  }

  /// Opens an app or switches to an input, as its tile on Glasshouse Home does.
  func open(_ item: AppItem) {
    guard let client else { return }
    Task {
      let tile: JSON = ["kind": item.input == nil ? "app" : "dev", "id": .string(item.id)]
      if (try? await client.post("/api/home/open", tile)) == nil {
        // A TV without Glasshouse Home, or an app it doesn't list.
        if let port = item.input {
          await send("input", .string(port == "tv" ? "livetv" : port))
        } else {
          await send("launchApp", .string(item.id))
        }
      }
      await refresh()
    }
  }

  func key(_ name: String) { run("rcu", .string(name), quiet: true) }

  /// Presses the digits one after the other, stopping if one fails or another TV is chosen.
  func type(channel: String) {
    let id = selectedID
    typing?.cancel()
    typing = Task {
      for digit in channel {
        guard !Task.isCancelled, id == selectedID, await send("rcu", .string(String(digit))) else { return }
        // Apart enough for the TV to tell two equal digits.
        try? await Task.sleep(for: .milliseconds(150))
      }
    }
  }

  func reading(_ name: String, _ reported: JSON) -> JSON {
    if let hold = held[name], hold.until > .now { return hold.value }
    return reported
  }

  // MARK: Readings

  var volume: Double? { reading("volume", stats["volume"]).double }
  var isMuted: Bool { reading("muted", stats["muted"]).isTrue }
  var isOLED: Bool { stats["capabilities"]["oled"].isTrue || !stats["oled"].isNull }
  /// Whether the TV has an app that lights the room with what is on screen.
  var hasAmbientLight: Bool { !stats["huesyncStreaming"].isNull || !stats["piccapCapture"].isNull }
  var isAwake: Bool { stats["powerState"]["systemOn"].bool != false }
  var isScreenOff: Bool { isAwake && stats["powerState"]["screenOn"].bool == false }
  /// The input or app on screen, as inputs name it: hdmi2, livetv, netflix.
  var currentID: String? {
    let short = stats["app"].string
    return short == "livetv" ? "tv" : short
  }

  var nowShowing: String {
    switch phase {
    case .connecting: String(localized: "Connecting…")
    case .unreachable: String(localized: "Not reachable")
    case .passwordNeeded, .tokenNeeded: String(localized: "Locked")
    case .online:
      if !isAwake { String(localized: "Standby") }
      else if isScreenOff { String(localized: "Screen off") }
      else { stats["display_title"].string ?? stats["app_name"].string ?? String(localized: "On") }
    }
  }

  func isShowing(_ item: AppItem) -> Bool {
    guard isAwake else { return false }
    return (item.input ?? item.id) == currentID || item.id == stats["app_id"].string
  }
}

extension [String] {
  /// With the wanted ones in their new order, in the places they had among
  /// them. The others, such as hidden ones, stay where they are.
  func rearranged(as wanted: [String]) -> [String] {
    var next = wanted.filter(contains).makeIterator()
    let moving = Set(wanted)
    return map { moving.contains($0) ? next.next() ?? $0 : $0 }
  }
}
