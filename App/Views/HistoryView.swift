import Charts
import SwiftUI

/// The TV's own records, drawn here: how hard it works, what was watched, and
/// what happened on it.
struct HistoryView: View {
  enum Page: String { case performance, watchTime, activity }
  @AppStorage("historyPage") private var page = Page.performance

  var body: some View {
    List {
      Section {
        Picker("Show", selection: $page) {
          Text("Performance").tag(Page.performance)
          Text("Watch Time").tag(Page.watchTime)
          Text("Activity").tag(Page.activity)
        }
        .pickerStyle(.segmented)
        .bareRow()
      }
      switch page {
      case .performance: PerformancePage()
      case .watchTime: WatchTimePage()
      case .activity: ActivityPage()
      }
    }
    .listSectionSpacing(.compact)
    .contentMargins(.top, 8, for: .scrollContent)
    .navigationTitle("Charts and History")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      NavigationLink { PerTV { DashboardView(tab: "metrics", title: "Metrics") } } label: { Label("All Metrics", systemImage: "safari") }
    }
  }
}

private extension View {
  /// A row with no card behind it.
  func bareRow() -> some View {
    listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
  }
}

private extension Color {
  static let chartFirst = adaptive(light: (0.039, 0.478, 0.353), dark: (0.184, 0.659, 0.478))
  static let chartSecond = adaptive(light: (0.165, 0.435, 0.859), dark: (0.357, 0.553, 0.937))

  private static func adaptive(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
    Color(UIColor { traits in
      let (red, green, blue) = traits.userInterfaceStyle == .dark ? dark : light
      return UIColor(red: red, green: green, blue: blue, alpha: 1)
    })
  }
}

/// Stands in for a page that has nothing to draw.
private struct PageNotice: View {
  let problem: String?

  var body: some View {
    Group {
      if let problem {
        ContentUnavailableView("Couldn’t Load the History", systemImage: "chart.xyaxis.line", description: Text(problem))
      } else {
        ProgressView().frame(maxWidth: .infinity, minHeight: 240)
      }
    }
    .bareRow()
  }
}

// MARK: Performance

private struct PerformancePage: View {
  typealias Sample = PerformanceHistory.Sample

  @Environment(TVStore.self) private var store
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dynamicTypeSize) private var typeSize
  @AppStorage("historyRange") private var range = "1h"
  @State private var history: PerformanceHistory?
  @State private var problem: String?
  /// One moment, read on every chart at once.
  @State private var moment: Date?

  private struct Key: Hashable { var range: String, active: Bool }

  var body: some View {
    Section {
      Picker("Time Range", selection: $range) {
        Text("5 Minutes").tag("5m")
        Text("1 Hour").tag("1h")
        Text("24 Hours").tag("24h")
      }
    }
    .task(id: Key(range: range, active: scenePhase == .active)) {
      while scenePhase == .active, !Task.isCancelled {
        await load()
        try? await Task.sleep(for: .seconds(range == "24h" ? 60 : 5))
      }
    }

    if let history {
      if history.samples.count < 2 {
        ContentUnavailableView("Gathering Readings", systemImage: "chart.xyaxis.line",
                               description: Text("The charts fill in as the TV takes a reading every few seconds."))
          .bareRow()
      } else {
        charts(history)
      }
    } else {
      PageNotice(problem: problem)
    }
  }

  @ViewBuilder private func charts(_ history: PerformanceHistory) -> some View {
    let picked = moment.flatMap(history.sample)
    if let cpu = history.figures(\.processor) {
      card("Processor", "cpu", history, picked, [.init(name: String(localized: "Processor"), color: .chartFirst, value: \.processor)],
           scale: 0...100, format: percent, detail: averageAndPeak(cpu, percent))
    }
    if let memory = history.figures(\.memory), history.memoryTotal > 0 {
      let total = history.memoryTotal
      let share = { (value: Double) in percent(value / total * 100) }
      card("Memory", "memorychip", history, picked, [.init(name: String(localized: "Memory"), color: .chartFirst, value: \.memory)],
           scale: 0...total, format: share, detail: averageAndPeak(memory, share))
    }
    if let down = history.figures(\.download) {
      let up = history.figures(\.upload)
      card("Network", "network", history, picked, [
        .init(name: String(localized: "Download"), color: .chartFirst, value: \.download),
        .init(name: String(localized: "Upload"), color: .chartSecond, isDashed: true, value: \.upload),
      ], scale: 0...Self.roundRate(max(down.peak, up?.peak ?? 0)), format: rate,
      detail: String(localized: "Peak \(rate(down.peak)) down"))
    }
    if let heat = history.figures(\.temperature) {
      card("Temperature", "thermometer.medium", history, picked,
           [.init(name: String(localized: "Temperature"), color: .chartFirst, value: \.temperature)],
           scale: max(0, ((heat.low - 5) / 5).rounded(.down) * 5)...((heat.peak + 5) / 5).rounded(.up) * 5, format: degrees,
           detail: String(localized: "Low \(degrees(heat.low)) · High \(degrees(heat.peak))"))
    }
    Section {} footer: {
      VStack(alignment: .leading, spacing: 4) {
        Text("Touch and hold a chart to read any moment.")
        if !history.offSpans.isEmpty { Text("Shaded: the TV or its screen was off.") }
        if history.since > history.from.addingTimeInterval(120) {
          Text("Glasshouse started at \(history.since.formatted(date: .omitted, time: .shortened)), so the charts begin there.")
        }
      }
    }
  }

  private func card(_ title: LocalizedStringKey, _ symbol: String, _ history: PerformanceHistory, _ picked: Sample?,
                    _ series: [HistoryChart.Series], scale: ClosedRange<Double>, format: @escaping (Double) -> String,
                    detail: String) -> some View {
    Section {
      VStack(alignment: .leading, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 6) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(title)
          }
          .font(.subheadline).foregroundStyle(.secondary)
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) { readings(history, picked, series, format) }
            VStack(alignment: .leading) { readings(history, picked, series, format) }
          }
          Text(picked.map { caption(history, $0) } ?? detail).font(.footnote).foregroundStyle(.secondary)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        }
        .accessibilityElement(children: .combine)
        HistoryChart(history: history, series: series, scale: scale, format: format, picked: picked?.date, moment: $moment)
      }
      .padding(.vertical, 6)
    }
  }

  private func readings(_ history: PerformanceHistory, _ picked: Sample?, _ series: [HistoryChart.Series],
                        _ format: @escaping (Double) -> String) -> some View {
    ForEach(series) { line in
      let value = picked.map { $0[keyPath: line.value] } ?? history.figures(line.value)?.last
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        if series.count > 1 {
          LineSample(isDashed: line.isDashed).stroke(line.color, style: line.stroke).frame(width: 18, height: 8)
          Text(line.name).font(.footnote).foregroundStyle(.secondary)
        }
        Text(value.map(format) ?? "–")
          .font(series.count > 1 ? .headline : .title2.weight(.semibold)).monospacedDigit()
      }
      .fixedSize()
    }
  }

  private func caption(_ history: PerformanceHistory, _ sample: Sample) -> String {
    let time = sample.date.formatted(date: .omitted, time: range == "5m" ? .standard : .shortened)
    guard let event = history.event(at: sample.date), !event.label.isEmpty else { return time }
    return "\(time) · \(event.label)"
  }

  private func averageAndPeak(_ figures: PerformanceHistory.Figures, _ format: (Double) -> String) -> String {
    String(localized: "Average \(format(figures.average)) · Peak \(format(figures.peak))")
  }

  private func percent(_ value: Double) -> String { (value / 100).formatted(.percent.precision(.fractionLength(0))) }
  private func rate(_ value: Double) -> String {
    String(localized: "\(Int64(value).formatted(.byteCount(style: .memory, spellsOutZero: false)))/s", comment: "A speed, such as 3 MB/s")
  }
  private func degrees(_ value: Double) -> String {
    Measurement(value: value, unit: UnitTemperature.celsius)
      .formatted(.measurement(width: .abbreviated, numberFormatStyle: .number.precision(.fractionLength(0))))
  }

  /// The next doubling from 64 kB, so the scale holds still between readings.
  private static func roundRate(_ peak: Double) -> Double {
    var top = 65_536.0
    while top < peak { top *= 2 }
    return top
  }

  private func load() async {
    guard let client = store.client else { return }
    let asked = range
    do {
      let answer = try await client.get("/api/perf", query: ["range": asked], timeout: 15)
      guard asked == range else { return }
      history = PerformanceHistory(answer)
      problem = history == nil ? String(localized: "This version of Glasshouse doesn’t keep it.") : nil
    } catch is CancellationError {
    } catch {
      if history == nil { problem = error.localizedDescription }
    }
  }
}

/// A short stretch of a line, as its key.
private struct LineSample: Shape {
  let isDashed: Bool

  func path(in rect: CGRect) -> Path {
    Path { path in
      path.move(to: CGPoint(x: rect.minX, y: rect.midY))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
    }
  }
}

private struct HistoryChart: View {
  struct Series: Identifiable {
    let name: String
    let color: Color
    var isDashed = false
    let value: KeyPath<PerformanceHistory.Sample, Double?>
    var id: String { name }
    var stroke: StrokeStyle { StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: isDashed ? [4, 4] : []) }
  }

  let history: PerformanceHistory
  let series: [Series]
  let scale: ClosedRange<Double>
  let format: (Double) -> String
  let picked: Date?
  @Binding var moment: Date?

  var body: some View {
    Chart {
      ForEach(history.offSpans, id: \.self) { span in
        RectangleMark(xStart: .value("From", span.lowerBound), xEnd: .value("To", span.upperBound))
          .foregroundStyle(.gray.opacity(0.18))
          .accessibilityHidden(true)
      }
      ForEach(series) { line in
        ForEach(history.samples) { sample in
          if let value = sample[keyPath: line.value] {
            LineMark(x: .value("Time", sample.date), y: .value(line.name, min(max(value, scale.lowerBound), scale.upperBound)),
                     series: .value("Series", "\(line.name) \(sample.run)"))
              .foregroundStyle(line.color)
              .lineStyle(line.stroke)
              .accessibilityLabel(sample.date.formatted(date: .omitted, time: .shortened))
              .accessibilityValue("\(line.name) \(format(value))")
          }
        }
      }
      if let picked {
        RuleMark(x: .value("Time", picked)).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1))
          .accessibilityHidden(true)
      }
    }
    .chartXScale(domain: history.from...history.to)
    .chartYScale(domain: scale)
    .chartXSelection(value: $moment)
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 3)) {
        AxisGridLine()
        AxisValueLabel(format: .dateTime.hour().minute())
      }
    }
    .chartYAxis {
      AxisMarks(values: [scale.lowerBound, (scale.lowerBound + scale.upperBound) / 2, scale.upperBound]) { mark in
        AxisGridLine()
        AxisValueLabel { if let value = mark.as(Double.self) { Text(format(value)) } }
      }
    }
    // Larger labels run into each other; the figures above grow instead.
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
    .frame(height: 140)
  }
}

// MARK: Watch time

private struct WatchTimePage: View {
  @Environment(TVStore.self) private var store
  @Environment(\.scenePhase) private var scenePhase
  @AppStorage("watchDays") private var days = 7
  @State private var history: WatchHistory?
  @State private var problem: String?
  @State private var isBusy = false
  @State private var touched: Date?
  @State private var chosen: Date?

  var body: some View {
    Group {
      if let history {
        if history.isEnabled { page(history) } else { invitation }
      } else {
        PageNotice(problem: problem)
      }
    }
    .task(id: scenePhase) {
      while scenePhase == .active, !Task.isCancelled {
        await load()
        try? await Task.sleep(for: .seconds(30))
      }
    }
  }

  /// Glasshouse leaves it off, as it is a record of what a household watches.
  private var invitation: some View {
    ContentUnavailableView {
      Label("Watch Time Is Off", systemImage: "hourglass")
    } description: {
      Text("Glasshouse can count how long each app and input is on screen. The record covers everyone who uses the TV, and stays on it for about a year.")
    } actions: {
      Button("Turn On") { keep(true) }
        .buttonStyle(.borderedProminent)
        .disabled(isBusy || !store.canControl)
    }
    .bareRow()
  }

  @ViewBuilder private func page(_ history: WatchHistory) -> some View {
    let bars = history.bars(days: days)
    let bar = bars.first { $0.date == chosen }
    let seconds = bar?.seconds ?? WatchHistory.sum(bars.map(\.seconds))
    let watched = WatchHistory.watched(seconds)

    Picker("Time Range", selection: $days) {
      Text("Today").tag(1)
      Text("7 Days").tag(7)
      Text("30 Days").tag(30)
    }
    .onChange(of: days) { chosen = nil }

    Section {
      VStack(alignment: .leading, spacing: 12) {
        HStack(alignment: .top) {
          VStack(alignment: .leading, spacing: 4) {
            Text(bar.map { title($0.date) } ?? String(localized: "Total")).font(.subheadline).foregroundStyle(.secondary)
            Text(duration(watched)).font(.title2.weight(.semibold)).monospacedDigit()
          }
          .accessibilityElement(children: .combine)
          Spacer()
          if chosen != nil { Button("Show All") { chosen = nil }.buttonStyle(.bordered) }
        }
        chart(bars)
      }
      .padding(.vertical, 6)
    } footer: {
      if !history.isClockSet { Text("The TV’s clock isn’t set yet. The time since it started is added once it is.") }
    }

    Section("Apps and Inputs") {
      let sources = seconds.filter { !WatchHistory.idle.contains($0.key) && $0.value >= 1 }
        .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
      if sources.isEmpty { Text("Nothing counted yet.").foregroundStyle(.secondary) }
      ForEach(sources, id: \.key) { key, value in
        VStack(alignment: .leading, spacing: 6) {
          LabeledContent(history.name(key), value: duration(value))
          ProgressView(value: min(1, value / max(1, watched))).tint(.chartFirst).accessibilityHidden(true)
        }
      }
      ForEach(WatchHistory.idle, id: \.self) { key in
        if let value = seconds[key], value >= 1 {
          LabeledContent(history.name(key), value: duration(value)).foregroundStyle(.secondary)
        }
      }
    }

    Section {
      Toggle("Keep Watch Time", isOn: Binding(get: { history.isEnabled }, set: keep))
        .disabled(isBusy || !store.canControl)
    } footer: {
      Text("Turning it off stops the counting. What was already recorded stays on the TV.")
    }
  }

  private func chart(_ bars: [WatchHistory.Bar]) -> some View {
    // Minutes within an hour, or hours within a day.
    let isToday = days == 1, size = isToday ? 60.0 : 3600.0
    let top = isToday ? 60 : max(1, (bars.map(\.watched).max() ?? 0) / size).rounded(.up)
    return Chart(bars) { bar in
      BarMark(x: .value("Time", bar.date, unit: isToday ? .hour : .day), y: .value("Watched", bar.watched / size))
        .foregroundStyle(Color.chartFirst.opacity(chosen == nil || chosen == bar.date ? 1 : 0.35))
        .cornerRadius(4)
        .accessibilityLabel(title(bar.date))
        .accessibilityValue(duration(bar.watched))
    }
    .chartYScale(domain: 0...top)
    .chartXSelection(value: $touched)
    // A tap picks a bar and leaves it picked; the usual gesture lets go of it.
    .chartGesture { chart in
      SpatialTapGesture().onEnded { chart.selectXValue(at: $0.location.x) }
    }
    .onChange(of: touched) { _, date in
      guard let date else { return }
      chosen = bars.last { $0.date <= date }?.date
      touched = nil
    }
    .chartXAxis {
      AxisMarks(values: .stride(by: isToday ? .hour : .day, count: isToday ? 6 : days == 7 ? 1 : 7)) { _ in
        AxisGridLine()
        if isToday { AxisValueLabel(format: .dateTime.hour()) }
        else if days == 7 { AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true) }
        else { AxisValueLabel(format: .dateTime.day().month(.abbreviated)) }
      }
    }
    .chartYAxis {
      AxisMarks(values: isToday ? .stride(by: 30) : .automatic(desiredCount: 3)) { mark in
        AxisGridLine()
        AxisValueLabel { if let value = mark.as(Double.self) { Text(duration(value * size)) } }
      }
    }
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
    .frame(height: 160)
  }

  private func title(_ date: Date) -> String {
    days == 1 ? date.formatted(date: .omitted, time: .shortened) : date.formatted(.dateTime.weekday(.wide).day().month())
  }

  private func duration(_ seconds: Double) -> String {
    Duration.seconds((seconds / 60).rounded() * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
  }

  private func keep(_ on: Bool) {
    isBusy = true
    Task {
      await store.send("setHistoryEnabled", .bool(on))
      await load()
      isBusy = false
    }
  }

  private func load() async {
    do {
      guard let answer = try await store.client?.get("/api/history", query: ["days": "31"], timeout: 15) else { return }
      history = WatchHistory(answer)
      problem = nil
    } catch is CancellationError {
    } catch {
      if history == nil { problem = error.localizedDescription }
    }
  }
}

// MARK: Activity

private struct ActivityPage: View {
  @Environment(TVStore.self) private var store
  @Environment(\.scenePhase) private var scenePhase
  @State private var events: [TVEvent]?
  @State private var problem: String?

  var body: some View {
    Group {
      if let events {
        if events.isEmpty {
          ContentUnavailableView("No Activity Yet", systemImage: "clock",
                                 description: Text("Changes of app, input and power appear here."))
            .bareRow()
        } else {
          Section {
            ForEach(events) { event in
              LabeledContent {
                Text(event.date, format: .dateTime.hour().minute())
              } label: {
                Label(event.label, systemImage: event.symbol)
              }
            }
          } footer: {
            Text("The last 24 hours, newest first. Cleared when Glasshouse restarts.")
          }
        }
      } else {
        PageNotice(problem: problem)
      }
    }
    .task(id: scenePhase) {
      while scenePhase == .active, !Task.isCancelled {
        await load()
        try? await Task.sleep(for: .seconds(10))
      }
    }
  }

  private func load() async {
    do {
      guard let answer = try await store.client?.get("/api/tv-activity", timeout: 15) else { return }
      events = answer["events"].array.compactMap(TVEvent.init)
      problem = nil
    } catch is CancellationError {
    } catch {
      if events == nil { problem = error.localizedDescription }
    }
  }
}
