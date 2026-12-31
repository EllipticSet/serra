import SwiftUI

struct StatusView: View {
  @Environment(TVStore.self) private var store

  @State private var page: Page?

  private enum Page { case history }

  var body: some View {
    ListAndPage(page: $page, first: store.isOnline ? .history : nil, opensFirst: true) { page in
      WhenConnected {
        List(selection: page) {
          Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
              if let temp = store.stats["temp"].double {
                tile("Temperature", "thermometer.medium",
                     Measurement(value: temp, unit: UnitTemperature.celsius).formatted(.measurement(width: .abbreviated, numberFormatStyle: .number.precision(.fractionLength(0)))),
                     fraction: temp / 100)
              }
              if let load = store.stats["load"].double {
                tile("Processor", "cpu", (load / 100).formatted(.percent.precision(.fractionLength(0))), fraction: load / 100)
              }
              if let total = store.stats["mem"]["total"].double, let free = store.stats["mem"]["avail"].double, total > 0 {
                let used = 1 - free / total
                tile("Memory", "memorychip", used.formatted(.percent.precision(.fractionLength(0))), fraction: used)
              }
              if let link = store.stats["wifi"]["link"].double, link > 0 {
                tile("Wi-Fi", "wifi", (link / 100).formatted(.percent.precision(.fractionLength(0))), fraction: link / 100)
              }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
          }

          Section("On Screen") {
            LabeledContent("Showing", value: store.nowShowing)
            row("Signal", store.stats["signal"].string)
            row("Dynamic Range", store.stats["picture"]["dynamicRange"].string)
            row("Refresh Rate", store.stats["screen_refresh_hz"].double.map { "\($0.formatted(.number.precision(.fractionLength(0...2)))) Hz" })
            row("Audio Format", store.stats["sound"]["input"]["codec"].string)
          }

          if store.isOLED {
            let oled = store.stats["oled"]
            Section("OLED Panel") {
              row("Hours of Use", hours(oled["panel_hours"]))
              row("Next Automatic Compensation", hours(oled["hours_until_comp"]))
              row("Next Pixel Refresher", hours(oled["hours_until_refresher"]))
              row("Compensation", oled["comp_status_label"].string)
            }
          }

          Section("TV") {
            row("Model", store.stats["device"]["model"].string)
            row("webOS", store.stats["system"]["webos"].string)
            row("Firmware", store.stats["system"]["firmware"].string)
            row("Glasshouse", store.stats["tvwebVersion"].string)
            row("On For", store.stats["uptime"].double.map {
              Duration.seconds($0).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
            })
            row("Storage Health", store.stats["emmc"]["health"].string)
            row("Remote Battery", store.stats["remote"]["battery"].double.map { ($0 / 100).formatted(.percent.precision(.fractionLength(0))) })
            row("Address", store.stats["address"].string)
          }

          Section {
            NavigationLink(value: Page.history) { Label("Charts and History", systemImage: "chart.xyaxis.line") }
          }
        }
        .listStyle(.insetGrouped)
        .refreshable { await store.refresh() }
      }
      .navigationTitle("Status")
    } detail: { _ in
      HistoryView()
    }
  }

  private func hours(_ value: JSON) -> String? {
    value.double.map { Measurement(value: $0, unit: UnitDuration.hours).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1)))) }
  }

  @ViewBuilder private func row(_ title: LocalizedStringKey, _ value: String?) -> some View {
    if let value { LabeledContent(title, value: value) }
  }

  private func tile(_ title: LocalizedStringKey, _ symbol: String, _ value: String, fraction: Double) -> some View {
    ReadingTile(title: title, symbol: symbol, value: value, fraction: fraction)
  }
}

private struct ReadingTile: View {
  @Environment(\.isBesidePage) private var isBesidePage
  let title: LocalizedStringKey
  let symbol: String
  let value: String
  let fraction: Double

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(title, systemImage: symbol).font(.subheadline).foregroundStyle(.secondary)
        .lineLimit(1).minimumScaleFactor(0.75)
      Text(value).font(.title.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
      ProgressView(value: min(max(fraction, 0), 1)).accessibilityHidden(true)
    }
    .padding(16)
    .background(isBesidePage ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)), in: .rect(cornerRadius: Metrics.corner))
    .accessibilityElement(children: .combine)
  }
}
