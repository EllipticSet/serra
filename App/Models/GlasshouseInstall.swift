import Foundation

/// An update of Glasshouse being installed. The TV tells when it downloads and
/// installs, but not how far it is, so as on its dashboard the bar moves on
/// time within each step, and fills only once the new version answers.
@MainActor @Observable
final class GlasshouseInstall {
  enum Step { case downloading, installing, restarting, done }

  private(set) var step = Step.downloading
  private(set) var version: String
  /// How long the restart has taken, once it is worth telling.
  private(set) var delay: Delay?

  enum Delay { case slow, missing }

  /// What it came to, for the store to act on.
  enum Outcome {
    case installed
    case nothingNewer
    case failed(String)
  }

  private let client: TVClient
  private let old: String?
  private var began = Date.now
  private var start = 0.0

  init(client: TVClient, version: String, from old: String?) {
    self.client = client
    self.version = version
    self.old = old.map(Self.bare)
  }

  /// From 0 to 1, nearing the end of the step without reaching it.
  func progress(at date: Date) -> Double {
    let (end, pace): (Double, TimeInterval) = switch step {
    case .downloading: (0.45, 1.5)
    case .installing: (0.58, 1.5)
    case .restarting: (0.95, 20)
    case .done: (1, 0)
    }
    guard pace > 0 else { return 1 }
    return start + (end - start) * (1 - exp(-max(0, date.timeIntervalSince(began)) / pace))
  }

  private func go(to next: Step) {
    let now = Date.now
    // By the restart, the work is done and what is left is waiting.
    start = next == .restarting ? max(progress(at: now), 0.6) : progress(at: now)
    began = now
    step = next
  }

  func run() async throws -> Outcome {
    let watch = Task {
      while !Task.isCancelled, step == .downloading {
        try? await Task.sleep(for: .seconds(1))
        let state = try? await client.get("/api/update", timeout: 2.5)["state"].string
        if !Task.isCancelled, step == .downloading, state == "installing" { go(to: .installing) }
      }
    }
    defer { watch.cancel() }
    var isConfirmed = false
    do {
      let answer = try await client.control("update", timeout: 180)
      if answer["updated"].bool == false { return .nothingNewer }
      if let latest = answer["latest"].string { version = latest }
      isConfirmed = true
    } catch TVError.unreachable {
      // The answer may be lost to the restart, or to Serra being in the background.
    }
    watch.cancel()
    try Task.checkCancellation()
    go(to: .restarting)
    return try await waitForRestart(isConfirmed: isConfirmed)
  }

  private func waitForRestart(isConfirmed: Bool) async throws -> Outcome {
    var isConfirmed = isConfirmed
    var since = Date.now
    while true {
      try await Task.sleep(for: .seconds(1.5))
      let answer = try? await client.get("/api/update", timeout: 3)
      try Task.checkCancellation()
      // As good as the answer that was lost: the files are in, the restart is next.
      if !isConfirmed, answer?["state"].string == "installed" {
        isConfirmed = true
        since = .now
      }
      let waited = Date.now.timeIntervalSince(since)
      if let answer, let installed = answer["installed"].string.map(Self.bare) {
        if installed == version || (old != nil && installed != old) {
          version = installed
          delay = nil
          go(to: .done)
          return .installed
        }
        let isWorking = ["checking", "downloading", "installing"].contains(answer["state"].string ?? "")
        // Still the old version, with nothing under way or long after it should have gone.
        if !isWorking, !isConfirmed || waited > 240 {
          return .failed(String(localized: "The update didn’t finish. The TV still has Glasshouse \(installed)."))
        }
      }
      delay = waited > 240 ? .missing : waited > 30 ? .slow : nil
    }
  }

  /// A version without the commit a build from the source adds: `0.80.1+55e51e5`.
  private static func bare(_ version: String) -> String { String(version.prefix { $0 != "+" }) }
}
