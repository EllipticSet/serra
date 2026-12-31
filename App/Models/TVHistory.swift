import Foundation

/// What was in front on the TV, or its power, at a moment.
struct TVEvent: Identifiable, Hashable {
  enum Kind: String {
    case app, off, screenOff, on, saverStart, saverEnd
  }

  let date: Date
  let kind: Kind
  let name: String
  let isInput: Bool
  var id: Self { self }

  init?(_ json: JSON) {
    guard let time = json["t"].double, let kind = json["kind"].string.flatMap(Kind.init) else { return nil }
    date = Date(timeIntervalSince1970: time / 1000)
    self.kind = kind
    name = json["title"].string ?? json["key"].string ?? ""
    isInput = json["input"].isTrue
  }

  var isOff: Bool { kind == .off || kind == .screenOff }

  var label: String {
    switch kind {
    case .app: name
    case .off: String(localized: "TV off")
    case .screenOff: String(localized: "Screen off")
    case .on: String(localized: "TV on")
    case .saverStart: String(localized: "Screen saver started")
    case .saverEnd: String(localized: "Screen saver ended")
    }
  }

  var symbol: String {
    switch kind {
    case .app: isInput ? "cable.connector" : "square.grid.2x2.fill"
    case .off: "power"
    case .screenOff: "moon.fill"
    case .on: "tv"
    case .saverStart, .saverEnd: "moon.zzz.fill"
    }
  }
}

/// The processor, memory, network and temperature over a stretch of time.
struct PerformanceHistory {
  struct Sample: Identifiable {
    let date: Date
    /// Samples with no gap between them. The line breaks where nothing was measured.
    let run: Int
    let processor, memory, download, upload, temperature: Double?
    var id: Date { date }
  }

  struct Figures {
    let last, average, low, peak: Double
  }

  /// More points than this can't be told apart on a phone.
  private static let shown = 240

  let from, to, since: Date
  let memoryTotal: Double
  let samples: [Sample]
  let events: [TVEvent]
  private let before: TVEvent?
  private let figures: [KeyPath<Sample, Double?>: Figures]

  init?(_ json: JSON) {
    guard let from = json["from"].double, let to = json["now"].double, to > from else { return nil }
    func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }
    self.from = date(from)
    self.to = date(to)
    since = date(json["since"].double ?? from)
    memoryTotal = json["memTotal"].double ?? 0
    events = json["events"].array.compactMap(TVEvent.init)
    before = TVEvent(json["before"])

    let columns = json["samples"], step = json["step"].double ?? 5000
    let times = columns["t"].array.map { $0.double ?? 0 }
    let cpu = columns["cpu"].array, mem = columns["mem"].array, temp = columns["temp"].array
    let rx = columns["rx"].array, tx = columns["tx"].array
    func value(_ column: [JSON], _ index: Int) -> Double? { column.indices.contains(index) ? column[index].double : nil }
    var all: [Sample] = [], run = 0
    for (index, time) in times.enumerated() {
      if index > 0, time - times[index - 1] > step * 2.5 { run += 1 }
      all.append(Sample(date: date(time), run: run, processor: value(cpu, index), memory: value(mem, index),
                        download: value(rx, index), upload: value(tx, index), temperature: value(temp, index)))
    }

    // Taken before thinning out, which would lose the peaks.
    var figures: [KeyPath<Sample, Double?>: Figures] = [:]
    for path in [\Sample.processor, \.memory, \.download, \.upload, \.temperature] {
      let values = all.compactMap { $0[keyPath: path] }
      guard let last = values.last, let low = values.min(), let peak = values.max() else { continue }
      figures[path] = Figures(last: last, average: values.reduce(0, +) / Double(values.count), low: low, peak: peak)
    }
    self.figures = figures
    samples = Self.thinned(all)
  }

  func figures(_ path: KeyPath<Sample, Double?>) -> Figures? { figures[path] }

  func sample(near date: Date) -> Sample? {
    samples.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
  }

  /// What was in front at a moment.
  func event(at date: Date) -> TVEvent? { events.last { $0.date <= date } ?? before }

  /// When the TV or its screen was off, so a flat line isn't read as an idle TV.
  var offSpans: [ClosedRange<Date>] {
    var spans: [ClosedRange<Date>] = [], start: Date?
    for event in (before.map { [$0] } ?? []) + events {
      if event.isOff {
        start = start ?? max(from, event.date)
      } else if let began = start {
        if event.date > began { spans.append(began...event.date) }
        start = nil
      }
    }
    if let start, start < to { spans.append(start...to) }
    return spans
  }

  private static func thinned(_ all: [Sample]) -> [Sample] {
    let size = Int((Double(all.count) / Double(shown)).rounded(.up))
    guard size > 1 else { return all }
    var result: [Sample] = [], group: [Sample] = []
    func close() {
      guard let first = group.first else { return }
      func mean(_ path: KeyPath<Sample, Double?>) -> Double? {
        let values = group.compactMap { $0[keyPath: path] }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
      }
      result.append(Sample(date: group[group.count / 2].date, run: first.run, processor: mean(\.processor), memory: mean(\.memory),
                           download: mean(\.download), upload: mean(\.upload), temperature: mean(\.temperature)))
      group = []
    }
    for sample in all {
      if group.count == size || (group.first.map { $0.run != sample.run } ?? false) { close() }
      group.append(sample)
    }
    close()
    return result
  }
}

/// How long the screen was on, and with what in front.
struct WatchHistory {
  struct Bar: Identifiable {
    let date: Date
    let seconds: [String: Double]
    var id: Date { date }
    var watched: Double { WatchHistory.watched(seconds) }
  }

  /// The TV on with nothing watched, counted apart.
  static let idle = ["screen_off", "screen_saver"]

  let isEnabled: Bool
  let isClockSet: Bool
  private let hours: [Date: [String: Double]]
  private let titles: JSON

  init(_ json: JSON) {
    isEnabled = json["enabled"].isTrue
    isClockSet = json["clockSet"].bool != false
    titles = json["titles"]
    var hours: [Date: [String: Double]] = [:]
    if case .object(let stamps) = json["hours"] {
      for (stamp, values) in stamps {
        // Kept by UTC hour, as 2026-10-14T19.
        guard let date = try? Date("\(stamp):00:00Z", strategy: .iso8601), case .object(let values) = values else { continue }
        hours[date] = values.compactMapValues(\.double)
      }
    }
    self.hours = hours
  }

  static func watched(_ seconds: [String: Double]) -> Double {
    seconds.reduce(0) { idle.contains($1.key) ? $0 : $0 + $1.value }
  }

  static func sum(_ all: some Sequence<[String: Double]>) -> [String: Double] {
    all.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: +) }
  }

  func name(_ key: String) -> String {
    switch key {
    case "screen_off": String(localized: "Screen off")
    case "screen_saver": String(localized: "Screen saver")
    default: titles[key].string ?? key
    }
  }

  /// Today by the hour, or the last days one by one, in this iPhone's time zone.
  func bars(days: Int, now: Date = .now) -> [Bar] {
    let calendar = Calendar.current
    guard days > 1 else {
      // 23 or 25 hours when the clocks change.
      guard let today = calendar.dateInterval(of: .day, for: now) else { return [] }
      return stride(from: today.start, to: today.end, by: 3600).map { start in
        let hour = start..<min(start + 3600, today.end)
        return Bar(date: start, seconds: Self.sum(hours.filter { hour.contains($0.key) }.values))
      }
    }
    var grouped: [Date: [String: Double]] = [:]
    for (hour, seconds) in hours { grouped[calendar.startOfDay(for: hour), default: [:]].merge(seconds, uniquingKeysWith: +) }
    let today = calendar.startOfDay(for: now)
    return (0..<days).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
      .map { Bar(date: $0, seconds: grouped[$0] ?? [:]) }
  }
}
