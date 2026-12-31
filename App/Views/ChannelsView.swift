import SwiftUI

/// The channels of Glasshouse's lineup, to find one and open it on the TV.
/// Their sources, guide and recordings stay on the web dashboard.
struct ChannelsView: View {
  @Environment(TVStore.self) private var store
  @State private var answer: JSON?
  @State private var lineup = Lineup()
  @State private var search = ""
  @State private var filter = Lineup.Filter.all
  /// The channel the TV has been asked for, until it answers.
  @State private var opening: String?
  /// The one Glasshouse is playing.
  @State private var playing: String?
  @State private var asking: Lineup.Channel?

  private static let path = "/api/iptv/lineup"

  var body: some View {
    // Taken apart once: there can be thousands.
    let answer = Binding(get: { self.answer }, set: { new in
      guard new != self.answer else { return }
      self.answer = new
      lineup = Lineup(new ?? .null)
      if !lineup.filters.contains(where: { $0.filter == filter }) { filter = .all }
    })
    TVPage(title: "Channels and IPTV", tab: "iptv", path: Self.path, isEmpty: { Lineup($0).isEmpty }, answer: answer) { _ in
      let groups = lineup.groups(filter, matching: search)
      List {
        if !store.isAwake {
          Section { Label("Turn the TV on to open a channel.", systemImage: "moon.zzz.fill").foregroundStyle(.secondary) }
        }
        ForEach(groups) { group in
          Section {
            ForEach(group.channels) { channel in
              Button { open(channel) } label: {
                ChannelRow(channel: channel, isOpening: opening == channel.id, isPlaying: channel.isPlayed(as: playing))
              }
              .buttonStyle(.plain)
              .disabled(!store.canControl || !store.isAwake || channel.problem != nil || opening != nil)
              .accessibilityHint("Opens it on the TV")
            }
          } header: {
            if let name = group.name { Text(name) }
          }
        }
      }
      .overlay {
        if groups.isEmpty {
          if !search.isEmpty {
            ContentUnavailableView.search(text: search)
          } else if lineup.isReading {
            ContentUnavailableView("Reading Channels…", systemImage: "list.bullet.rectangle", description: Text("The TV is going through its sources."))
          }
        }
      }
      .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Channel Name or Number")
      .autocorrectionDisabled()
      .toolbar {
        if lineup.filters.count > 1 {
          Menu("Show", systemImage: "line.3.horizontal.decrease") {
            Picker("Show", selection: $filter) {
              ForEach(lineup.filters, id: \.filter) { Text($0.name).tag($0.filter) }
            }
            .pickerStyle(.inline)
          }
          .accessibilityValue(lineup.filters.first { $0.filter == filter }?.name ?? "")
        }
        NavigationLink { PerTV { DashboardView(tab: "iptv", title: "Channels and IPTV") } } label: {
          Label("Sources, Guide and Recordings", systemImage: "safari")
        }
      }
      .sheet(item: $asking) { channel in
        PINView(channel: channel) { token in open(channel, token: token) }
      }
      .task(id: lineup.isReading) {
        // A source just added is still being read: its channels come a little later.
        while lineup.isReading, !Task.isCancelled {
          try? await Task.sleep(for: .seconds(4))
          if let new = try? await store.client?.get(Self.path, timeout: 20), new["ok"].bool != false { answer.wrappedValue = new }
        }
      }
      .task {
        while !Task.isCancelled, await readPlaying() { try? await Task.sleep(for: .seconds(10)) }
      }
    }
  }

  /// False where this version of Glasshouse doesn't say what it plays.
  @discardableResult
  private func readPlaying() async -> Bool {
    guard let client = store.client else { return false }
    do {
      playing = try await client.get("/api/iptv/nowplaying")["nowPlaying"]["id"].string
    } catch TVError.notOffered {
      return false
    } catch {}
    return true
  }

  /// The PIN's token is used this once and kept nowhere.
  private func open(_ channel: Lineup.Channel, token: String? = nil) {
    guard let client = store.client, opening == nil else { return }
    opening = channel.id
    Task {
      var body: [String: JSON] = ["pl": .string(channel.playlist), "key": .string(channel.key)]
      if let token { body["token"] = .string(token) }
      do {
        // The first time, the TV may have its player to install.
        try await client.post("/api/iptv/play", .object(body), timeout: 60)
        opening = nil
        await store.refresh()
        // It says what it plays once the picture is there.
        try? await Task.sleep(for: .seconds(2))
        await readPlaying()
        return
      } catch is CancellationError {
      } catch TVError.refused("pin") {
        asking = channel
      } catch TVError.refused("channel") {
        store.failure = String(localized: "The TV no longer has this channel.")
      } catch TVError.refused("refused") {
        store.failure = String(localized: "The TV couldn’t open this channel.")
      } catch {
        store.failure = error.localizedDescription
      }
      opening = nil
    }
  }
}

/// The channels as Glasshouse arranges them: sections, favorites and lists.
private struct Lineup {
  enum Filter: Hashable {
    case all, favorites
    case section(String), list(String)
  }

  struct Channel: Identifiable, Hashable {
    let id: String
    let playlist: String
    let key: String
    let name: String
    let number: String?
    let logo: String?
    let section: String?
    let isFavorite: Bool
    let isRadio: Bool
    let isLocked: Bool
    /// Why it can't be opened, if so.
    let problem: String?
    /// The other sources that carry it, any of which may be the one played.
    let sources: [String]

    init?(_ item: JSON) {
      guard let id = item["id"].string, let playlist = item["pl"].string, let key = item["key"].string else { return nil }
      self.id = id
      self.playlist = playlist
      self.key = key
      name = item["name"].string ?? key
      number = item["number"].string ?? item["number"].int.map(String.init)
      logo = item["logo"].string
      section = item["sid"].string
      isFavorite = item["fav"].isTrue
      isRadio = item["radio"].isTrue
      isLocked = item["locked"].isTrue
      sources = item["sources"].array.compactMap { $0["id"].string }
      problem = if item["missing"].isTrue {
        String(localized: "No longer in its source")
      } else if item["pending"].isTrue {
        String(localized: "Being read by the TV")
      } else {
        switch item["unplayable"].string {
        case nil: nil
        case "drm": String(localized: "Protected, can’t be played here")
        case "offline": String(localized: "Offline or unreachable")
        case "blocked": String(localized: "Blocked, or asks for a sign-in")
        case "gone": String(localized: "No longer available")
        default: String(localized: "Can’t be played on this TV")
        }
      }
    }

    func isPlayed(as playing: String?) -> Bool {
      guard let playing else { return false }
      return id == playing || sources.contains(playing)
    }

    func matches(_ search: String) -> Bool {
      name.localizedStandardContains(search) || number?.hasPrefix(search) == true
    }
  }

  struct Group: Identifiable {
    let id: String
    var name: String?
    var channels: [Channel]
  }

  private(set) var filters: [(filter: Filter, name: String)] = []
  private(set) var isReading = false
  private var sections: [Group] = []
  private var lists: [Group] = []
  private var favorites: [Channel] = []

  var isEmpty: Bool { sections.isEmpty && !isReading }

  init(_ answer: JSON = .null) {
    let channels = answer["channels"].array.compactMap(Channel.init)
    let known = Dictionary(channels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let bySection = Dictionary(grouping: channels) { $0.section ?? "" }
    isReading = answer["sections"].array.contains { $0["state"] == "pending" }
    let named = answer["sections"].array.compactMap { item -> Group? in
      guard let id = item["id"].string, let channels = bySection[id] else { return nil }
      return Group(id: id, name: Self.name(item), channels: channels)
    }
    let ids = Set(named.map(\.id)), loose = channels.filter { !ids.contains($0.section ?? "") }
    sections = named + (loose.isEmpty ? [] : [Group(id: "", name: String(localized: "Channels"), channels: loose)])
    favorites = answer["favourites"].array.compactMap { $0.string.flatMap { known[$0] } }
    lists = answer["lists"].array.compactMap { item in
      let channels = item["ids"].array.compactMap { $0.string.flatMap { known[$0] } }
      guard let id = item["id"].string, let name = item["name"].string, !channels.isEmpty else { return nil }
      return Group(id: id, name: name, channels: channels)
    }
    filters = [(.all, String(localized: "All Channels"))]
    if !favorites.isEmpty { filters.append((.favorites, String(localized: "Favorites"))) }
    filters += lists.map { (.list($0.id), $0.name ?? $0.id) }
    if sections.count > 1 { filters += sections.map { (.section($0.id), $0.name ?? $0.id) } }
  }

  func groups(_ filter: Filter, matching search: String) -> [Group] {
    let all: [Group] = switch filter {
    case .all: sections
    case .favorites: [Group(id: "favorites", name: String(localized: "Favorites"), channels: favorites)]
    case .section(let id): sections.filter { $0.id == id }
    case .list(let id): lists.filter { $0.id == id }
    }
    let search = search.trimmingCharacters(in: .whitespaces)
    guard !search.isEmpty else { return all.filter { !$0.channels.isEmpty } }
    return all.compactMap { group in
      let found = group.channels.filter { $0.matches(search) }
      return found.isEmpty ? nil : Group(id: group.id, name: group.name, channels: found)
    }
  }

  private static func name(_ section: JSON) -> String {
    if let name = section["name"].string { return name }
    // The TV's own channels, by where they come from.
    return switch section["tuner"].string {
    case nil: section["group"].string ?? String(localized: "Channels")
    case "satellite": String(localized: "Satellite")
    case "aerial": String(localized: "Aerial")
    case "cable": String(localized: "Cable")
    default: String(localized: "Live TV")
    }
  }
}

private struct ChannelRow: View {
  let channel: Lineup.Channel
  let isOpening: Bool
  let isPlaying: Bool

  var body: some View {
    HStack(spacing: 14) {
      TVImage(address: channel.logo, corner: 4) {
        Image(systemName: channel.isRadio ? "radio.fill" : "tv.fill").foregroundStyle(.tint)
      }
      .frame(width: 44, height: 32)
      VStack(alignment: .leading, spacing: 2) {
        Text(channel.name)
        if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
      }
      Spacer(minLength: 0)
      if isOpening {
        ProgressView()
      } else if isPlaying {
        Image(systemName: "speaker.wave.2.fill").foregroundStyle(.tint).accessibilityLabel("Playing")
      }
      if channel.isLocked { Image(systemName: "lock.fill").foregroundStyle(.secondary).accessibilityHidden(true) }
      if channel.isFavorite { Image(systemName: "star.fill").foregroundStyle(.secondary).accessibilityLabel("Favorite") }
    }
    .font(.body)
    .contentShape(.rect)
    .opacity(channel.problem == nil ? 1 : 0.5)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isPlaying ? .isSelected : [])
  }

  private var detail: String? {
    let parts = [channel.number, channel.problem ?? (channel.isLocked ? String(localized: "Asks for the PIN") : nil)].compactMap(\.self)
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }
}

/// Asks for the PIN set on Glasshouse. The TV checks it, and Serra doesn't keep it.
private struct PINView: View {
  @Environment(TVStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  let channel: Lineup.Channel
  let accepted: (String) -> Void
  @State private var pin = ""
  @State private var problem: String?
  @State private var isChecking = false
  @FocusState private var isFocused: Bool

  var body: some View {
    NavigationStack {
      Form {
        Section {
          SecureField("PIN", text: $pin)
            .keyboardType(.numberPad)
            .focused($isFocused)
            .onChange(of: pin) {
              let digits = String(pin.filter { ("0"..."9").contains($0) }.prefix(4))
              if digits != pin { pin = digits }
            }
        } footer: {
          if let problem {
            Text(problem).foregroundStyle(.red)
          } else {
            Text("The 4 digits set on Glasshouse for locked channels. Serra doesn’t keep them.")
          }
        }
      }
      .navigationTitle(channel.name)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Open", systemImage: "checkmark", action: check).disabled(pin.count != 4 || isChecking)
        }
      }
      .onAppear { isFocused = true }
    }
    .presentationDetents([.medium, .large])
  }

  private func check() {
    guard let client = store.client else { return }
    isChecking = true
    Task {
      do {
        let answer = try await client.post("/api/iptv/pin", ["action": "check", "pin": .string(pin)])
        guard let token = answer["token"].string else { throw TVError.refused(nil) }
        dismiss()
        accepted(token)
      } catch {
        problem = switch error as? TVError {
        case .refused("wrong"): String(localized: "That PIN isn’t right.")
        case .refused("wait"): TVError.tooManyTries.localizedDescription
        case .refused("none"): String(localized: "No PIN is set on Glasshouse any more. Close this and try again.")
        default: error.localizedDescription
        }
        pin = ""
        isChecking = false
      }
    }
  }
}
