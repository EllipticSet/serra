import BackgroundTasks
import SwiftUI
import UserNotifications

/// Looks for new versions of Serra itself among the releases on GitHub, and
/// only once the user has asked for it.
@MainActor @Observable
final class AppUpdate {
  /// A release, as its tag names it: `v1.0-build.4`.
  struct Release: Codable, Equatable {
    let version: String
    let build: Int
    let page: URL

    var name: String { "\(version) (\(build))" }

    init?(tag: String, page: URL) {
      guard let match = tag.wholeMatch(of: /v(\d+(?:\.\d+)*)-build\.(\d+)/), let build = Int(match.2),
            page.scheme == "https", page.host() == "github.com" else { return nil }
      self.version = String(match.1)
      self.build = build
      self.page = page
    }

    func isNewer(than version: String, build: Int) -> Bool {
      switch Self.compare(self.version, version) {
      case .orderedDescending: true
      case .orderedAscending: false
      // Built from the source, it has no build number to go by.
      case .orderedSame: build > 0 && self.build > build
      }
    }

    private static func compare(_ first: String, _ second: String) -> ComparisonResult {
      let a = first.split(separator: ".").map { Int($0) ?? 0 }, b = second.split(separator: ".").map { Int($0) ?? 0 }
      for index in 0..<max(a.count, b.count) {
        let x = index < a.count ? a[index] : 0, y = index < b.count ? b[index] : 0
        if x != y { return x < y ? .orderedAscending : .orderedDescending }
      }
      return .orderedSame
    }
  }

  static let repository = URL(string: "https://github.com/EllipticSet/serra")!
  /// Also in Info.plist, among the tasks iOS may run.
  static let task = "org.bg.serra.app-update"
  private static let notice = "appUpdate"
  private static let permissions: UNAuthorizationOptions = [.alert, .sound, .badge]
  private static let latest = URL(string: "https://api.github.com/repos/EllipticSet/serra/releases/latest")!
  private static let interval: TimeInterval = 24 * 60 * 60

  static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
  /// Zero where the app was built from the source: only releases are numbered.
  static let build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap(Int.init) ?? 0

  private(set) var isOn: Bool
  private(set) var isChecking = false
  private(set) var problem: String?
  private(set) var lastCheck: Date?
  /// Whether iOS keeps Serra from showing notifications.
  private(set) var isSilenced = false
  private var release: Release?
  /// Whether Glasshouse has an update too, as last heard from the TV.
  private var glasshouseWaits: Bool

  private let defaults = UserDefaults.standard
  private let taps = NoticeTaps()

  init() {
    isOn = defaults.bool(forKey: "appUpdateCheck")
    lastCheck = defaults.object(forKey: "appUpdateLastCheck") as? Date
    glasshouseWaits = defaults.bool(forKey: "glasshouseUpdateWaits")
    release = defaults.data(forKey: "appUpdateRelease").flatMap { try? JSONDecoder().decode(Release.self, from: $0) }
    // Set now, so a tap that opens the app isn't missed.
    UNUserNotificationCenter.current().delegate = taps
  }

  /// The release waiting to be installed.
  var available: Release? {
    release.flatMap { $0.isNewer(than: Self.version, build: Self.build) ? $0 : nil }
  }

  func glasshouseUpdate(waits: Bool) async {
    glasshouseWaits = waits
    defaults.set(waits, forKey: "glasshouseUpdateWaits")
    await showBadge()
  }

  /// The updates waiting, on the app's icon. Shown only with permission, and
  /// while Serra checks for updates.
  private func showBadge() async {
    let count = isOn ? (available == nil ? 0 : 1) + (glasshouseWaits ? 1 : 0) : 0
    try? await UNUserNotificationCenter.current().setBadgeCount(count)
  }

  func set(_ on: Bool) async {
    guard on != isOn else { return }
    isOn = on
    defaults.set(on, forKey: "appUpdateCheck")
    let center = UNUserNotificationCenter.current()
    if on {
      _ = try? await center.requestAuthorization(options: Self.permissions)
      await readPermission()
      await showBadge()
      // Switched off again while iOS was asking.
      if isOn { await check() }
    } else {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.task)
      center.removeDeliveredNotifications(withIdentifiers: [Self.notice])
      defaults.removeObject(forKey: "appUpdateAnnounced")
      await showBadge()
    }
  }

  func phaseChanged(to phase: ScenePhase) async {
    switch phase {
    case .active:
      await readPermission()
      if isOn, !isSilenced {
        // Adds the badge to a permission given before there was one, without asking again.
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: Self.permissions)
      }
      // An update may have been installed since.
      await showBadge()
      await checkIfDue()
    case .background:
      schedule()
    default:
      break
    }
  }

  /// iOS decides when, and may not at all if Serra is rarely opened.
  func runInBackground() async {
    schedule()
    await checkIfDue()
  }

  func check() async {
    guard !isChecking else { return }
    isChecking = true
    defer { isChecking = false }
    problem = nil
    do {
      release = try await Self.fetch()
      lastCheck = .now
      defaults.set(lastCheck, forKey: "appUpdateLastCheck")
      defaults.set(release.flatMap { try? JSONEncoder().encode($0) }, forKey: "appUpdateRelease")
      await showBadge()
      await announce()
    } catch {
      problem = String(localized: "Couldn’t ask GitHub. Try again later.")
    }
  }

  private func checkIfDue() async {
    guard isOn else { return }
    if let lastCheck, abs(lastCheck.timeIntervalSinceNow) < Self.interval {
      // Found before notifications were allowed, perhaps.
      await announce()
    } else {
      await check()
    }
  }

  private func schedule() {
    guard isOn else { return }
    let request = BGAppRefreshTaskRequest(identifier: Self.task)
    request.earliestBeginDate = max(.now, (lastCheck ?? .distantPast) + Self.interval)
    try? BGTaskScheduler.shared.submit(request)
  }

  private func readPermission() async {
    isSilenced = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
  }

  /// Notifies of each release once.
  private func announce() async {
    guard isOn, let available, defaults.string(forKey: "appUpdateAnnounced") != available.name else { return }
    let center = UNUserNotificationCenter.current()
    guard await center.notificationSettings().authorizationStatus == .authorized else { return }
    let content = UNMutableNotificationContent()
    content.title = String(localized: "Serra \(available.version) is available")
    content.body = String(localized: "Tap to see what’s new and download it.")
    content.sound = .default
    content.userInfo = ["page": available.page.absoluteString]
    do {
      try await center.add(UNNotificationRequest(identifier: Self.notice, content: content, trigger: nil))
      defaults.set(available.name, forKey: "appUpdateAnnounced")
    } catch {}
  }

  /// The latest release, or nil where none is out yet.
  private static func fetch() async throws -> Release? {
    var request = URLRequest(url: latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(for: request)
    switch (response as? HTTPURLResponse)?.statusCode {
    case 200:
      struct Answer: Decodable { let tag_name: String, html_url: URL }
      let answer = try JSONDecoder().decode(Answer.self, from: data)
      guard let release = Release(tag: answer.tag_name, page: answer.html_url) else { throw URLError(.cannotParseResponse) }
      return release
    case 404:
      return nil
    default:
      throw URLError(.badServerResponse)
    }
  }
}

/// Shows the notice even while Serra is open, and opens the release when tapped.
private final class NoticeTaps: NSObject, UNUserNotificationCenterDelegate {
  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                              withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    completionHandler([.banner, .list, .sound])
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                              withCompletionHandler completionHandler: @escaping () -> Void) {
    if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
       let page = (response.notification.request.content.userInfo["page"] as? String).flatMap(URL.init) {
      UIApplication.shared.open(page)
    }
    completionHandler()
  }
}
