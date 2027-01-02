import SwiftUI

/// LG's own settings, drawn from the rows Glasshouse describes: only those
/// this TV has, with its own choices and ranges.
struct TVSettingsView: View {
  enum Source: Hashable {
    case picture
    case sections([String])
  }

  @Environment(TVStore.self) private var store
  let title: LocalizedStringKey
  let source: Source
  @State private var rows: [JSON]?
  @State private var problem: String?
  @State private var isResetting = false

  var body: some View {
    Form {
      ForEach(groups, id: \.name) { group in
        Section {
          ForEach(group.rows, id: \.self) { SettingRow(row: $0, set: set) }
        } header: {
          if let heading = Self.headings[group.name] { Text(heading) }
        }
      }
      if source == .picture, !groups.isEmpty {
        Section {
          Button("Reset This Picture Mode…", role: .destructive) { isResetting = true }
            .alert("Reset this picture mode?", isPresented: $isResetting) {
              Button("Reset", role: .destructive) { store.run("pictureReset") }
              Button("Cancel", role: .cancel) {}
            } message: {
              Text("Its settings go back to LG’s defaults for what is on screen.")
            }
        }
      }
    }
    .disabled(!store.canControl)
    .overlay {
      if let problem {
        ContentUnavailableView("Couldn’t Load Settings", systemImage: "exclamationmark.triangle.fill", description: Text(problem))
      } else if rows == nil {
        ProgressView()
      } else if groups.isEmpty {
        ContentUnavailableView("Nothing to Adjust", systemImage: "slider.horizontal.3",
                               description: Text("This TV doesn’t offer these settings, or not for what is on screen."))
      }
    }
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .refreshable { await load() }
    // Again after each change, made here or in Adjust.
    .task(id: store.settingsRevision) { await load() }
  }

  private static let headings: [String: LocalizedStringKey] = [
    "mode": "Mode", "aspect": "Aspect", "brightness": "Brightness", "colour": "Colour", "clarity": "Clarity",
    "motion": "Motion", "whiteBalance": "White Balance", "cms": "Colour Management", "tuning": "Fine Tuning",
    "avsync": "Audio Sync", "equaliser": "Equaliser", "aiPicture": "AI Picture", "subtitles": "Subtitles",
    "accessibility": "Accessibility", "hdmi1": "HDMI 1", "hdmi2": "HDMI 2", "hdmi3": "HDMI 3", "hdmi4": "HDMI 4",
  ]

  private var groups: [(name: String, rows: [JSON])] {
    let all = rows ?? []
    let shown = all.filter { row in
      // Multipoint white balance has an editor of its own on the web dashboard.
      guard ["switch", "choice", "number"].contains(row["type"].string ?? "") else { return false }
      // Some matter only while another is on, such as the voice's speed.
      guard let needs = row["needs"].string else { return true }
      return all.contains { $0["id"].string == needs && $0["on"].isTrue }
    }
    var result: [(name: String, rows: [JSON])] = []
    for row in shown {
      let name = row["port"].int.map { "hdmi\($0)" } ?? row["group"].string ?? row["section"].string ?? ""
      if let index = result.firstIndex(where: { $0.name == name }) { result[index].rows.append(row) }
      else { result.append((name, [row])) }
    }
    return result
  }

  private func load() async {
    guard let client = store.client else { return }
    do {
      let answer = switch source {
      case .picture: try await client.get("/api/picture", timeout: 15)
      case .sections(let names): try await client.get("/api/lgsettings", query: ["section": names.joined(separator: ",")], timeout: 15)
      }
      rows = answer["rows"].array
      problem = nil
    } catch is CancellationError {
    } catch {
      if rows == nil { problem = error.localizedDescription }
    }
  }

  private func set(_ row: JSON, _ key: String, _ value: JSON) {
    if let index = rows?.firstIndex(where: { $0["id"] == row["id"] }) { rows?[index][key] = value }
    store.run("lgSetting", .object(["id": row["id"], key: value]))
  }
}

/// One of LG's settings, with the control its type asks for.
struct SettingRow: View {
  let row: JSON
  var showsDetail = true
  let set: (JSON, String, JSON) -> Void

  var body: some View {
    // Already in the user's language, from the TV.
    let title = row["title"].string ?? row["id"].string ?? ""
    VStack(alignment: .leading, spacing: 4) {
      switch row["type"].string {
      case "switch":
        Toggle(title, isOn: Binding(get: { row["on"].isTrue }, set: { set(row, "on", .bool($0)) }))
      case "choice":
        Picker(title, selection: Binding(get: { row["value"] }, set: { if $0 != row["value"] { set(row, "value", $0) } })) {
          ForEach(row["choices"].array, id: \.self) { choice in
            Text(choice["label"].string ?? choice["value"].string ?? "").tag(choice["value"])
              .selectionDisabled(choice["active"].bool == false)
          }
        }
        .pickerStyle(.menu)
      default:
        let low = row["min"].double ?? 0
        TVSlider(title: Text(verbatim: title), value: row["value"].double ?? low, range: low...max(low + 1, row["max"].double ?? 100), format: signed) {
          set(row, "value", .number($0))
        }
      }
      if showsDetail, let detail = row["desc"].string {
        Text(detail).font(.footnote).foregroundStyle(.secondary)
      }
      if row["active"].bool == false {
        Text("Not available for what is on screen now.").font(.footnote).foregroundStyle(.secondary)
      }
    }
    .disabled(row["active"].bool == false)
  }

  /// A range either side of 0 reads as LG's menu shows it.
  private func signed(_ value: Int) -> String {
    guard (row["min"].double ?? 0) < 0, value != 0 else { return value.formatted() }
    if row["track"].string == "tint" { return value < 0 ? "R\(-value)" : "G\(value)" }
    if row["id"].string == "audioBalance" { return value < 0 ? String(localized: "Left \(-value)") : String(localized: "Right \(value)") }
    return value.formatted(.number.sign(strategy: .always()))
  }
}
