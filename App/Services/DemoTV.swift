import Foundation

/// A pretend TV, so the app can be tried without one. Answers the same paths
/// as Glasshouse and remembers changes until the app closes.
actor DemoTV {
  static let shared = DemoTV()

  private var stats: JSON = [
    "ok": true, "tvwebVersion": "0.202.0",
    "device": ["name": "LG OLED65C2", "model": "OLED65C26LD"],
    "system": ["webos": "9.2.0", "firmware": "03.33.95"],
    "temp": 44, "load": 23, "mem": ["total": 1_536_000, "avail": 850_000], "uptime": 93_600,
    "wifi": ["link": 76, "level": -52], "netTotal": ["iface": "wlan0"],
    "emmc": ["life": "0-10%", "health": ">90%"],
    "remote": ["battery": 80, "connected": true],
    "powerState": ["systemOn": true, "screenOn": true],
    "sleepTimer": "off", "muted": false, "volume": 18, "volume_control": "level",
    "app_id": "com.webos.app.hdmi2", "display_title": "PlayStation 5 (HDMI2)", "app": "hdmi2",
    "sound": [
      "output": "TV Speaker", "output_raw": "tv_speaker",
      "outputs": [
        ["id": "tv_speaker", "name": "TV Speaker"], ["id": "external_arc", "name": "HDMI ARC"],
        ["id": "external_optical", "name": "Optical"],
      ],
    ],
    "picture": [
      "dynamicRange": "HDR10", "mode_raw": "expert1", "backlight": 65, "energySaving": "off",
      "modes": [
        ["value": "cinema", "label": "Cinema"], ["value": "expert1", "label": "ISF Expert (Bright)"],
        ["value": "game", "label": "Game Optimizer"], ["value": "normal", "label": "Standard"],
      ],
    ],
    "capabilities": ["oled": true],
    "oled": [
      "panel_hours": 3214, "hours_until_comp": 2.5, "hours_until_refresher": 786, "comp_status_label": "Idle",
      "refresher_status": "Idle", "screen_shift": "on", "logo_dimming": "light",
    ],
  ]

  private var running: Set<String> = ["netflix", "youtube.leanback.v4"]
  private var adBlock = "off"
  private var acr = true
  private var saver = "stock"
  /// One release behind, to show how an update looks.
  private var version = "0.202.0"
  private let latest = "0.203.0"
  private var autoCheck = true
  private var keepsHistory = true
  private var update: JSON {
    ["ok": true, "installed": .string(version), "latest": .string(latest), "available": .bool(version != latest), "autoCheck": .bool(autoCheck),
     "notes": .string(String(localized: "A pretend update, to see how one is installed."))]
  }

  private var rows: [JSON] = [
    ["id": "contrast", "section": "picture", "group": "brightness", "type": "number", "title": "Contrast", "desc": "How bright the brightest parts are.", "value": 85, "min": 0, "max": 100],
    ["id": "brightness", "section": "picture", "group": "brightness", "type": "number", "title": "Black level", "desc": "How dark the darkest parts are.", "value": 50, "min": 0, "max": 100],
    ["id": "color", "section": "picture", "group": "colour", "type": "number", "title": "Colour depth", "desc": "How strong the colours are.", "value": 55, "min": 0, "max": 100],
    ["id": "tint", "section": "picture", "group": "colour", "type": "number", "track": "tint", "title": "Tint", "desc": "Balance between red and green.", "value": 0, "min": -50, "max": 50],
    ["id": "sharpness", "section": "picture", "group": "clarity", "type": "number", "title": "Sharpness", "desc": "How crisp edges look.", "value": 10, "min": 0, "max": 50],
    ["id": "motion", "section": "picture", "group": "motion", "type": "choice", "title": "TruMotion", "desc": "Smooths movement.", "value": "off", "choices": [["value": "off", "label": "Off"], ["value": "cinema", "label": "Cinematic"], ["value": "smooth", "label": "Smooth"]]],
    ["id": "soundMode", "section": "sound", "type": "choice", "title": "Sound mode", "desc": "The TV speakers’ sound.", "value": "standard", "choices": [["value": "standard", "label": "Standard"], ["value": "movie", "label": "Cinema"], ["value": "music", "label": "Music"]]],
    ["id": "autoVolume", "section": "sound", "type": "switch", "title": "Auto volume", "desc": "Evens out loud and quiet channels.", "on": false],
    ["id": "audioBalance", "section": "sound", "type": "number", "title": "Balance", "desc": "Between the left and right speakers.", "value": 0, "min": -50, "max": 50],
    ["id": "freesync", "section": "game", "type": "switch", "title": "AMD FreeSync", "desc": "Matches the screen to the console’s frame rate.", "on": true],
    ["id": "blackStabilizer", "section": "game", "type": "number", "title": "Black stabiliser", "desc": "Lifts detail in dark scenes.", "value": 10, "min": 0, "max": 20],
    ["id": "simplinkEnable", "section": "devices", "type": "switch", "title": "SIMPLINK (HDMI-CEC)", "desc": "Lets the TV and its devices control each other.", "on": true],
    ["id": "noSignalOff", "section": "timers", "type": "switch", "title": "Off with no signal", "desc": "Switches off after 15 minutes without a signal.", "on": true],
    ["id": "subtitles", "section": "subtitles", "type": "switch", "title": "Subtitles", "desc": "Shows subtitles on live TV.", "on": false],
  ]

  private let apps: [(String, String)] = [
    ("netflix", "Netflix"), ("youtube.leanback.v4", "YouTube"), ("com.plexapp.android", "Plex"),
    ("amazon", "Prime Video"), ("spotify-beehive", "Spotify"), ("com.webos.app.browser", "Web Browser"),
  ]
  private let inputs: [(String, String)] = [
    ("tv", "Live TV"), ("hdmi1", "Apple TV"), ("hdmi2", "PlayStation 5"), ("hdmi3", "HDMI 3"), ("hdmi4", "HDMI 4"),
  ]

  func get(_ path: String, query: [String: String]) -> JSON {
    switch path {
    case "/api/caps":
      return ["ok": true, "version": .string(version), "allowControl": true, "allowPower": true, "pointer": true]
    case "/api/stats":
      return stats
    case "/api/home/catalogue":
      return [
        "ok": true,
        "apps": .array(apps.map { ["id": .string($0.0), "title": .string($0.1)] }),
        "devices": .array(inputs.map { ["id": .string($0.0), "name": .string($0.1), "input": .string($0.0)] }),
      ]
    case "/api/apps":
      let open = apps.filter { running.contains($0.0) }
      return [
        "ok": true, "installed": .array(apps.map { ["id": .string($0.0), "title": .string($0.1)] }),
        "running": .array(open.map { ["id": .string($0.0), "title": .string($0.1)] }),
      ]
    case "/api/picture":
      return ["ok": true, "available": true, "writable": true, "rows": .array(rows.filter { $0["section"] == "picture" })]
    case "/api/lgsettings":
      let wanted = (query["section"] ?? "").split(separator: ",").map(String.init)
      return ["ok": true, "rows": .array(rows.filter { wanted.contains($0["section"].string ?? "") })]
    case "/api/privacy":
      var watching: [JSON] = [], ads: [JSON] = []
      if acr { watching.append(["label": .string(String(localized: "Screen recognition is on")), "action": "acr", "value": false]) }
      if adBlock == "off" { ads.append(["label": .string(String(localized: "LG’s ad servers can be reached")), "action": "setAdBlock", "value": "ads"]) }
      return [
        "ok": true,
        "adblock": ["mode": .string(adBlock), "count": 537, "adCount": 284],
        "simple": ["total": .number(Double(watching.count + ads.count)), "areas": [
          ["id": "watching", "name": .string(String(localized: "Screen recognition")), "detail": .string(String(localized: "LG identifying what you watch, to target ads at you.")), "items": .array(watching)],
          ["id": "ads", "name": .string(String(localized: "Ad tracking")), "detail": .string(String(localized: "Advertisers tracking the TV across apps.")), "items": .array(ads)],
        ]],
      ]
    case "/api/screensaver":
      let modes = [("stock", "LG default"), ("clock", "Clock"), ("pelagia", "Pelagia"), ("starfield", "Starfield"), ("fireworks", "Fireworks")]
      return ["ok": true, "writable": true, "available": true, "current": .string(saver),
              "modes": .array(modes.map { ["id": .string($0.0), "label": .string($0.1), "available": true] })]
    case "/api/perf":
      return performance(query["range"] ?? "5m")
    case "/api/history":
      return watchTime(days: 31)
    case "/api/tv-activity":
      return ["ok": true, "events": .array(events().reversed())]
    case "/api/update":
      return update
    default:
      return ["ok": false]
    }
  }

  func post(_ path: String, _ body: JSON) -> JSON {
    if path == "/api/apps/close" {
      if body["all"].isTrue { running = [] } else if let id = body["id"].string { running.remove(id) }
    }
    if path == "/api/home/open", let id = body["id"].string {
      if body["kind"] == "dev" {
        show(id, from: inputs, prefix: "com.webos.app.")
      } else {
        show(id, from: apps, prefix: "")
        running.insert(id)
      }
    }
    guard path == "/api/control" else { return ["ok": true] }
    let value = body["value"]
    switch body["action"].string {
    case "updateCheck": return update
    case "setHistoryEnabled": keepsHistory = value.isTrue
    case "updateAutoCheck":
      autoCheck = value.isTrue
      return update
    case "update":
      version = latest
      stats["tvwebVersion"] = .string(version)
    case "volume": stats["volume"] = value
    case "volumeStep": stats["volume"] = .number(min(100, max(0, (stats["volume"].double ?? 0) + (value.double ?? 0))))
    case "mute": stats["muted"] = value
    case "backlight": stats["picture"]["backlight"] = value
    case "pictureMode": stats["picture"]["mode_raw"] = value
    case "energySaving": stats["picture"]["energySaving"] = value
    case "soundOutput": stats["sound"]["output_raw"] = value
    case "sleepTimer": stats["sleepTimer"] = value
    case "screenShift": stats["oled"]["screen_shift"] = value.isTrue ? "on" : "off"
    case "logoDimming": stats["oled"]["logo_dimming"] = value
    case "screenOff": stats["powerState"]["screenOn"] = false
    case "screenOn": stats["powerState"]["screenOn"] = true
    case "powerOff": stats["powerState"]["systemOn"] = false
    case "powerOn": stats["powerState"] = ["systemOn": true, "screenOn": true]
    case "refresherSchedule": stats["oled"]["refresher_status"] = "Scheduled"
    case "refresherCancel": stats["oled"]["refresher_status"] = "Idle"
    case "setAdBlock": adBlock = value.string ?? "off"
    case "acr": acr = value.isTrue
    case "privacyAllOff":
      acr = false
      if adBlock == "off" { adBlock = "ads" }
    case "screensaverMode": saver = value["mode"].string ?? value.string ?? saver
    case "lgSetting":
      if let index = rows.firstIndex(where: { $0["id"] == value["id"] }) {
        if value["on"].isNull { rows[index]["value"] = value["value"] } else { rows[index]["on"] = value["on"] }
      }
    default: break
    }
    return ["ok": true]
  }

  /// An evening's changes, by hours ago.
  private func events() -> [JSON] {
    let now = Date.now.timeIntervalSince1970 * 1000
    let list: [(Double, String, String?, Bool)] = [
      (20, "off", nil, false), (9, "on", nil, false), (8.9, "app", "Live TV", true), (6.5, "app", "Netflix", false),
      (4.2, "screenOff", nil, false), (3.6, "on", nil, false), (3.5, "app", "YouTube", false), (0.6, "app", "PlayStation 5", true),
    ]
    return list.map { hours, kind, title, isInput in
      ["t": .number(now - hours * 3_600_000), "kind": .string(kind), "title": title.map { .string($0) } ?? .null, "input": .bool(isInput)]
    }
  }

  private func performance(_ range: String) -> JSON {
    let now = Date.now.timeIntervalSince1970 * 1000
    let step = range == "24h" ? 60_000.0 : 5000.0
    let span = range == "24h" ? 86_400_000.0 : range == "1h" ? 3_600_000.0 : 300_000.0
    var columns: [String: [JSON]] = [:]
    for time in stride(from: (now - span) / step, through: now / step, by: 1).map({ $0.rounded(.up) * step }) where time <= now {
      let ago = (now - time) / 3_600_000, isOff = (9.0..<20).contains(ago)
      let slow = sin(time / 900_000), fast = sin(time / 23_000) * cos(time / 61_000)
      let values: [(String, Double)] = [
        ("t", time), ("cpu", isOff ? 3 + fast : 26 + slow * 9 + fast * 11), ("mem", isOff ? 520_000 : 760_000 + slow * 70_000 + fast * 9000),
        ("rx", isOff ? 300 : max(2000, 1_900_000 + slow * 900_000 + fast * 1_400_000)), ("tx", isOff ? 120 : 60_000 + fast * 45_000),
        ("temp", isOff ? 34 : 45 + slow * 4 + fast),
      ]
      for (key, value) in values { columns[key, default: []].append(.number(value)) }
    }
    let from = now - span, all = events()
    return [
      "ok": true, "range": .string(range), "now": .number(now), "from": .number(from), "step": .number(step),
      "memTotal": 1_536_000, "since": .number(from), "samples": .object(columns.mapValues { .array($0) }),
      "events": .array(all.filter { ($0["t"].double ?? 0) >= from }), "before": all.last { ($0["t"].double ?? 0) < from } ?? .null,
    ]
  }

  private func watchTime(days: Int) -> JSON {
    var hours: [String: JSON] = [:]
    let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
    for day in 0..<days {
      guard let start = calendar.date(byAdding: .day, value: -day, to: today) else { continue }
      let plan: [(Int, String, Int)] = [
        (8, "livetv", 900 + day * 37 % 1200), (19, "livetv", 1800 + day * 211 % 1700), (20, "netflix", 3400 - day * 97 % 1500),
        (21, day % 3 == 0 ? "hdmi2" : "netflix", 3000 - day * 171 % 2400), (22, "youtube.leanback.v4", day * 331 % 2700),
        (22, "screen_saver", day * 53 % 500),
      ]
      for (hour, key, seconds) in plan where seconds > 0 {
        guard let date = calendar.date(byAdding: .hour, value: hour, to: start), date < .now else { continue }
        let stamp = String(date.ISO8601Format().prefix(13))
        var values = hours[stamp] ?? .object([:])
        values[key] = .number(Double(seconds))
        hours[stamp] = values
      }
    }
    return ["ok": true, "enabled": .bool(keepsHistory), "clockSet": true, "hours": .object(hours),
            "titles": ["livetv": "Live TV", "netflix": "Netflix", "hdmi2": "PlayStation 5", "youtube.leanback.v4": "YouTube"]]
  }

  private func show(_ id: String, from list: [(String, String)], prefix: String) {
    stats["app_id"] = .string(prefix + (id == "tv" ? "livetv" : id))
    stats["app"] = .string(id == "tv" ? "livetv" : id)
    stats["display_title"] = .string(list.first { $0.0 == id }?.1 ?? id)
  }
}
