import PhotosUI
import SwiftUI

/// The TV's inputs: their names, pictures and order, and which are offered.
struct InputsView: View {
  @Environment(TVStore.self) private var store
  @State private var answer: JSON?
  @State private var editing: InputTile?

  var body: some View {
    TVPage(title: "Inputs", tab: "inputs", path: InputTile.path, isEmpty: { InputTile.all(in: $0).isEmpty }, answer: $answer) { catalogue in
      let tiles = InputTile.all(in: catalogue)
      let isRecent = catalogue["layout"]["sort"]["dev"] == "recent"
      List {
        Section {
          NavigationLink { PerTV { HDMIView() } } label: { Label("HDMI Signal", systemImage: "waveform") }
        }
        Section {
          Picker("Order", selection: Binding(get: { isRecent }, set: { recent in
            if recent != isRecent { save(["sort": ["dev": recent ? "recent" : "custom"]]) }
          })) {
            Text("Your Order").tag(false)
            Text("Last Opened First").tag(true)
          }
          .pickerStyle(.menu)
          .disabled(!store.canControl)
        }
        Section {
          ForEach(tiles) { tile in
            Button { editing = tile } label: { InputRow(tile: tile) }
              .buttonStyle(.plain)
              .disabled(!store.canControl)
              .accessibilityHint("Edits this input")
              .swipeActions {
                if store.canControl {
                  Button(tile.isHidden ? "Show" : "Hide", systemImage: tile.isHidden ? "eye" : "eye.slash") {
                    setHidden(tile, !tile.isHidden, in: catalogue)
                  }
                }
              }
          }
          .onMove(perform: isRecent || !store.canControl ? nil : { from, to in
            var ids = tiles.map(\.id)
            ids.move(fromOffsets: from, toOffset: to)
            let order = JSON.array(ids.map(JSON.string))
            answer?["order"]["dev"] = order
            save(["order": ["dev": order]])
          })
        } footer: {
          Text("The order and hidden inputs apply to Serra, Glasshouse Home and its input bar. LG’s own list of inputs doesn’t change.")
        }
        Section {
          DashboardLink(label: "Input Bar and No Signal Screen", tab: "inputs", title: "Inputs")
        }
      }
      .toolbar {
        if !isRecent, store.canControl, tiles.count > 1 { EditButton() }
      }
      .sheet(item: $editing) { tile in
        InputEditor(tile: tile, hidden: catalogue["layout"]["hidden"]["dev"].array) { await reload() }
      }
    }
  }

  private func setHidden(_ tile: InputTile, _ isHidden: Bool, in catalogue: JSON) {
    let list = JSON.array(tile.hiding(isHidden, in: catalogue["layout"]["hidden"]["dev"].array))
    answer?["layout"]["hidden"]["dev"] = list
    save(["hidden": ["dev": list]])
  }

  private func save(_ patch: JSON) {
    Task {
      do { try await store.client?.post("/api/home/layout", patch) } catch { store.failure = error.localizedDescription }
      await reload()
    }
  }

  private func reload() async {
    if let new = try? await store.client?.get(InputTile.path, timeout: 20), new["ok"].bool != false { answer = new }
    await store.loadCatalogue()
  }
}

struct InputTile: Identifiable, Hashable {
  let id: String
  let device: JSON
  var isHidden: Bool

  /// Where Glasshouse keeps them.
  static let path = "/api/home/catalogue"

  /// The inputs in the order Glasshouse keeps, hidden ones too.
  static func all(in catalogue: JSON) -> [InputTile] {
    let hidden = Set(catalogue["layout"]["hidden"]["dev"].array)
    var all = catalogue["devices"].array
    // On Glasshouse Home only, among its inputs.
    if catalogue["enabled"].isTrue, !catalogue["guideTile"].isNull { all.append(catalogue["guideTile"]) }
    let found = all.compactMap { device in
      device["id"].string.map { InputTile(id: $0, device: device, isHidden: hidden.contains(.string($0))) }
    }
    let order = catalogue["order"]["dev"].array.compactMap(\.string)
    return order.compactMap { id in found.first { $0.id == id } } + found.filter { !order.contains($0.id) }
  }

  var isTuner: Bool { device["tuner"].isTrue }
  var isGuide: Bool { device["kind"] == "guide" }
  var name: String { isGuide ? String(localized: "TV Guide") : device["name"].string ?? id }
  var defaultName: String { device["defaultName"].string ?? name }
  var picture: String? { device["picture"].string }
  var symbol: String { isTuner ? "antenna.radiowaves.left.and.right" : isGuide ? "list.bullet.rectangle" : device["unused"].isTrue ? "cable.connector.slash" : "cable.connector" }

  /// The name Glasshouse keeps its picture under.
  var pictureName: String {
    if let picture, let name = URLComponents(string: picture)?.queryItems?.first(where: { $0.name == "name" })?.value { return name }
    return String(("tile-input." + id.replacing(/[^a-zA-Z0-9._-]/, with: ".")).prefix(128))
  }

  var place: String {
    let port = device["port"].int ?? 0
    if isTuner { return String(localized: "Live TV") }
    return switch device["kind"].string {
    case "guide": String(localized: "On Glasshouse Home only")
    case "usb": String(localized: "USB")
    case "dms": String(localized: "Media server")
    case "av": String(localized: "AV")
    case "component": String(localized: "Component")
    case "airplay": "AirPlay"
    case "screenshare": String(localized: "Screen Share")
    case "allinputs": String(localized: "LG’s list of inputs")
    default:
      if let via = device["via"].string { String(localized: "HDMI \(port), through \(via)") } else { String(localized: "HDMI \(port)") }
    }
  }

  var state: String? {
    if isHidden { return String(localized: "Hidden") }
    if device["unused"].isTrue { return String(localized: "Nothing connected") }
    if device["noSignal"].isTrue { return String(localized: "No signal") }
    return nil
  }

  func hiding(_ isHidden: Bool, in list: [JSON]) -> [JSON] {
    list.filter { $0 != .string(id) } + (isHidden ? [.string(id)] : [])
  }
}

private struct InputRow: View {
  let tile: InputTile

  var body: some View {
    HStack(spacing: 14) {
      TVImage(address: tile.picture, corner: 8) {
        Image(systemName: tile.symbol).font(.title3).foregroundStyle(.tint)
      }
      .frame(width: 36, height: 36)
      VStack(alignment: .leading, spacing: 2) {
        Text(tile.name)
        let detail = [tile.place == tile.name ? nil : tile.place, tile.state].compactMap(\.self)
        if !detail.isEmpty {
          Text(detail.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 0)
      if tile.isHidden {
        Image(systemName: "eye.slash").foregroundStyle(.secondary).accessibilityHidden(true)
      }
    }
    .opacity(tile.isHidden ? 0.6 : 1)
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }
}

/// An icon to give an input, drawn as its standard one is.
private struct InputIcon: Identifiable, Hashable {
  let symbol: String
  let name: String
  var id: String { symbol }

  static let all = [
    InputIcon(symbol: "cable.connector", name: String(localized: "Cable")),
    InputIcon(symbol: "cable.coaxial", name: String(localized: "Antenna Cable")),
    InputIcon(symbol: "antenna.radiowaves.left.and.right", name: String(localized: "Antenna")),
    InputIcon(symbol: "tv", name: String(localized: "TV")),
    InputIcon(symbol: "play.tv", name: String(localized: "Streaming")),
    InputIcon(symbol: "mediastick", name: String(localized: "Media Stick")),
    InputIcon(symbol: "gamecontroller", name: String(localized: "Game Controller")),
    InputIcon(symbol: "arcade.stick.console", name: String(localized: "Arcade Console")),
    InputIcon(symbol: "desktopcomputer", name: String(localized: "Desktop Computer")),
    InputIcon(symbol: "laptopcomputer", name: String(localized: "Laptop")),
    InputIcon(symbol: "pc", name: String(localized: "PC")),
    InputIcon(symbol: "server.rack", name: String(localized: "Server")),
    InputIcon(symbol: "externaldrive", name: String(localized: "Drive")),
    InputIcon(symbol: "opticaldisc", name: String(localized: "Disc Player")),
    InputIcon(symbol: "recordingtape", name: String(localized: "Tape Recorder")),
    InputIcon(symbol: "film", name: String(localized: "Film")),
    InputIcon(symbol: "videoprojector", name: String(localized: "Projector")),
    InputIcon(symbol: "hifispeaker", name: String(localized: "Speaker")),
    InputIcon(symbol: "hifireceiver", name: String(localized: "Receiver")),
    InputIcon(symbol: "music.note", name: String(localized: "Music")),
    InputIcon(symbol: "radio", name: String(localized: "Radio")),
    InputIcon(symbol: "camera", name: String(localized: "Camera")),
    InputIcon(symbol: "photo", name: String(localized: "Photos")),
    InputIcon(symbol: "globe", name: String(localized: "Web")),
    InputIcon(symbol: "sportscourt", name: String(localized: "Sports")),
    InputIcon(symbol: "sofa", name: String(localized: "Living Room")),
    InputIcon(symbol: "popcorn", name: String(localized: "Popcorn")),
    InputIcon(symbol: "star", name: String(localized: "Favorite")),
  ]
}

/// The icons to choose from, with the chosen one outlined.
private struct IconGallery: View {
  @Binding var chosen: InputIcon?
  @ScaledMetric(relativeTo: .title2) private var side = 48

  var body: some View {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: side), spacing: 8)], spacing: 8) {
      ForEach(InputIcon.all) { icon in
        let isChosen = icon == chosen
        Button { chosen = icon } label: {
          Image(systemName: icon.symbol).font(.title2).foregroundStyle(.tint)
            .frame(maxWidth: .infinity, minHeight: side)
            .background(.fill.tertiary, in: .rect(cornerRadius: 12))
            .overlay {
              if isChosen { RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 2) }
            }
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(icon.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
      }
    }
    .padding(.vertical, 4)
  }
}

/// One input's name and picture, and whether it is offered.
struct InputEditor: View {
  @Environment(TVStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  let tile: InputTile
  let hidden: [JSON]
  let saved: () async -> Void
  @State private var name: String
  @State private var isShown: Bool
  @State private var picked: PhotosPickerItem?
  @State private var newPicture: UIImage?
  @State private var newIcon: InputIcon?
  @State private var isPictureRemoved = false
  @State private var problem: String?
  @State private var isBusy = false

  init(tile: InputTile, hidden: [JSON], saved: @escaping () async -> Void) {
    self.tile = tile
    self.hidden = hidden
    self.saved = saved
    _name = State(initialValue: tile.name)
    _isShown = State(initialValue: !tile.isHidden)
  }

  var body: some View {
    NavigationStack {
      Form {
        if !tile.isTuner, !tile.isGuide {
          Section {
            TextField("Name", text: $name, prompt: Text(verbatim: tile.defaultName))
              .submitLabel(.done)
          } header: {
            Text("Name")
          } footer: {
            Text("Glasshouse uses this name too. Leave it empty to go back to \(tile.defaultName).")
          }
        }
        if !tile.isGuide { picture }
        Section {
          Toggle("Show This Input", isOn: $isShown)
        } footer: {
          if let problem { Text(problem).foregroundStyle(.red) }
        }
      }
      .disabled(isBusy)
      .navigationTitle(tile.name)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", systemImage: "checkmark", action: save).disabled(isBusy)
        }
      }
      .task(id: picked) {
        guard let picked else { return }
        let data = try? await picked.loadTransferable(type: Data.self)
        // An icon may have been chosen meanwhile.
        guard !Task.isCancelled else { return }
        if let data, let image = UIImage(data: data) {
          newPicture = image
          newIcon = nil
          isPictureRemoved = false
          problem = nil
        } else {
          problem = String(localized: "That picture couldn’t be opened.")
        }
      }
    }
  }

  private var picture: some View {
    Section {
      HStack {
        Spacer()
        Group {
          if let newIcon {
            Image(systemName: newIcon.symbol).font(.largeTitle).foregroundStyle(.tint).accessibilityLabel(newIcon.name)
          } else if let newPicture {
            Image(uiImage: newPicture).resizable().scaledToFit().clipShape(.rect(cornerRadius: 16)).accessibilityHidden(true)
          } else {
            TVImage(address: isPictureRemoved ? nil : tile.picture, corner: 16) {
              Image(systemName: tile.symbol).font(.largeTitle).foregroundStyle(.tint)
            }
          }
        }
        .frame(width: 88, height: 88)
        Spacer()
      }
      IconGallery(chosen: Binding(get: { newIcon }, set: { icon in
        newIcon = icon
        picked = nil
        newPicture = nil
        isPictureRemoved = false
        problem = nil
      }))
      PhotosPicker(selection: $picked, matching: .images) { Label("Choose Picture…", systemImage: "photo.badge.plus") }
      if newIcon != nil || newPicture != nil || (tile.picture != nil && !isPictureRemoved) {
        Button("Use the Standard Icon", systemImage: "arrow.uturn.backward") {
          picked = nil
          newPicture = nil
          newIcon = nil
          isPictureRemoved = tile.picture != nil
        }
      }
    } header: {
      Text("Icon")
    } footer: {
      Text("Your choice is kept on the TV, and Glasshouse Home shows it too.")
    }
  }

  private func save() {
    guard let client = store.client else { return }
    var patch: [String: JSON] = [:]
    let new = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let wanted = new.isEmpty ? tile.defaultName : String(new.prefix(60))
    if wanted != tile.name { patch["deviceNames"] = [tile.id: .string(wanted == tile.defaultName ? "" : wanted)] }
    if isShown == tile.isHidden { patch["hidden"] = ["dev": .array(tile.hiding(!isShown, in: hidden))] }
    isBusy = true
    problem = nil
    Task {
      do {
        if !patch.isEmpty { try await client.post("/api/home/layout", .object(patch)) }
        if let newIcon {
          guard let png = IconPicture.png(of: newIcon.symbol) else { throw TVError.refused(String(localized: "That picture couldn’t be opened.")) }
          try await client.uploadPicture(png, name: tile.pictureName)
        } else if let newPicture {
          guard let png = Self.icon(newPicture) else { throw TVError.refused(String(localized: "That picture couldn’t be opened.")) }
          try await client.uploadPicture(png, name: tile.pictureName)
        } else if isPictureRemoved {
          try await client.post("/api/home/card-icons/remove", ["name": .string(tile.pictureName)])
        }
        await saved()
        dismiss()
      } catch {
        problem = error.localizedDescription
        isBusy = false
      }
    }
  }

  /// Fitted in the square PNG the web dashboard makes for the same picture.
  private static func icon(_ image: UIImage) -> Data? {
    let side = 360.0, format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    format.preferredRange = .standard
    guard image.size.width > 0, image.size.height > 0 else { return nil }
    let scale = min(side / image.size.width, side / image.size.height)
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { _ in
      image.draw(in: CGRect(origin: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), size: size))
    }
  }
}

/// What each HDMI port receives, as far as the TV can tell.
struct HDMIView: View {
  @Environment(TVStore.self) private var store
  @State private var answer: JSON?

  var body: some View {
    TVPage(title: "HDMI Signal", tab: "inputs", path: "/api/hdmi", every: .seconds(5),
           isEmpty: { $0["inputs"].array.isEmpty }, answer: $answer) { hdmi in
      List {
        ForEach(hdmi["inputs"].array, id: \.self["id"]) { port in
          Section {
            ForEach(readings(port), id: \.name) { reading in
              LabeledContent(reading.name, value: reading.value)
            }
          } header: {
            Text(heading(port))
          }
        }
      }
    }
  }

  private func heading(_ port: JSON) -> String {
    let number = String(localized: "HDMI \(port["port"].int ?? 0)")
    let label = port["label"].string ?? ""
    // Without a device the label is the port's own, as HDMI 3 or HDMI_3.
    let isOwn = label.isEmpty || label.wholeMatch(of: /(?i)hdmi[ _]?\d/) != nil
    return [number, isOwn ? nil : label, port["earc"].isTrue ? "eARC" : nil].compactMap(\.self).joined(separator: " · ")
  }

  private func readings(_ port: JSON) -> [(name: String, value: String)] {
    let link = port["link"], signal = port["signal"], isLocked = link["locked"].isTrue
    let isOnScreen = port["active"].isTrue
    var list: [(name: String, value: String)] = []
    func add(_ name: String, _ value: String?) {
      if let value, !value.isEmpty { list.append((name, value)) }
    }

    let hasPicture = isLocked || !signal.isNull
    add(String(localized: "Status"),
        isOnScreen ? String(localized: "On screen")
          : hasPicture ? String(localized: "Linked, not on screen")
          : port["deviceSeen"].isTrue || link["powered"].isTrue ? String(localized: "Device seen, no signal")
          : port["cableOnly"].isTrue ? String(localized: "Cable only") : String(localized: "Nothing connected"))
    guard hasPicture else { return list }

    if let width = link["width"].int, let height = link["height"].int {
      add(String(localized: "Resolution"), "\(width) × \(height)")
    } else {
      add(String(localized: "Resolution"), signal["resolution"].string?.replacing("x", with: " × "))
    }
    add(String(localized: "Refresh Rate"), (link["refreshHz"].double ?? signal["refreshHz"].double).map { "\($0.formatted()) Hz" })
    add(String(localized: "Color"), [link["chroma"].string, link["bpc"].int.map { String(localized: "\($0)-bit") }].compactMap(\.self).joined(separator: " · "))
    if isOnScreen { add(String(localized: "Dynamic Range"), store.stats["signal_format"]["type_display"].string) }
    if let used = link["payloadGbps"].double {
      add(String(localized: "Bandwidth"), link["link"]["rawGbps"].double.map { String(localized: "\(used.formatted()) of \($0.formatted()) Gbps") }
        ?? "\(used.formatted()) Gbps")
    }
    add(String(localized: "Copy Protection"), link["hdcp"].string.flatMap { $0 == "None" ? String(localized: "None") : $0 })
    var features: [String] = []
    if link["vrr"].isTrue {
      if let low = link["vrrMinHz"].int, let high = link["vrrMaxHz"].int { features.append("VRR \(low)–\(high) Hz") } else { features.append("VRR") }
    }
    for (key, name) in [("allm", "ALLM"), ("qms", "QMS"), ("dsc", "DSC"), ("dolby", "Dolby Vision")] where link[key].isTrue { features.append(name) }
    add(String(localized: "In Use"), features.joined(separator: ", "))
    if let errors = link["errors"].int {
      add(String(localized: "Link Errors"), errors == 0 ? String(localized: "None")
        : link["errorsAtLeast"].isTrue ? String(localized: "\(errors) or more") : errors.formatted())
    }
    add(String(localized: "Connected For"), time(since: link["connectedAt"]))
    add(String(localized: "Picture Steady For"), time(since: link["steadyAt"]))
    return list
  }

  private func time(since stamp: JSON) -> String? {
    guard let start = stamp.double else { return nil }
    let seconds = max(60, Date.now.timeIntervalSince1970 - start / 1000)
    return Duration.seconds((seconds / 60).rounded() * 60)
      .formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
  }
}
