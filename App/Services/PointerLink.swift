import Foundation

/// Sends touchpad movement to the TV's pointer. Movement is gathered and sent
/// about 60 times a second over a WebSocket, or by POST where that isn't offered.
@MainActor
final class PointerLink {
  private let client: TVClient
  private let usesSocket: Bool
  private var socket: URLSessionWebSocketTask?
  private var pendingX = 0.0
  private var pendingY = 0.0
  private var scrollY = 0.0
  private var flushing: Task<Void, Never>?

  init(client: TVClient, usesSocket: Bool) {
    self.client = client
    self.usesSocket = usesSocket
  }

  func move(_ dx: Double, _ dy: Double) {
    pendingX += dx
    pendingY += dy
    scheduleFlush()
  }

  func scroll(_ dy: Double) {
    scrollY += dy
    scheduleFlush()
  }

  func click() { send(["click": true]) }

  func close() {
    flushing?.cancel()
    flushing = nil
    socket?.cancel(with: .goingAway, reason: nil)
    socket = nil
  }

  private func scheduleFlush() {
    guard flushing == nil else { return }
    flushing = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(self?.usesSocket == true ? 16 : 60))
      guard !Task.isCancelled, let self else { return }
      self.flushing = nil
      self.flush()
    }
  }

  private func flush() {
    var body: [String: JSON] = [:]
    let x = pendingX.rounded(.towardZero), y = pendingY.rounded(.towardZero)
    if x != 0 || y != 0 {
      pendingX -= x
      pendingY -= y
      body["move"] = [["dx": .number(x), "dy": .number(y)]]
    }
    let scroll = scrollY.rounded(.towardZero)
    if scroll != 0 {
      scrollY -= scroll
      body["scroll"] = ["dx": 0, "dy": .number(scroll)]
    }
    if !body.isEmpty { send(.object(body)) }
  }

  private func send(_ body: JSON) {
    guard client.demo == nil else { return }
    guard usesSocket, let data = try? JSONEncoder().encode(body) else {
      Task { _ = try? await client.post("/api/pointer", body) }
      return
    }
    let socket = openSocket()
    socket?.send(.string(String(decoding: data, as: UTF8.self))) { [weak self] error in
      guard error != nil else { return }
      // Opened again with the next movement.
      Task { @MainActor in if self?.socket === socket { self?.socket = nil } }
    }
  }

  private func openSocket() -> URLSessionWebSocketTask? {
    if let socket, socket.closeCode == .invalid { return socket }
    guard let url = client.url("/api/pointer", scheme: "ws") else { return nil }
    let task = URLSession.shared.webSocketTask(with: client.request(url))
    task.resume()
    socket = task
    return task
  }
}
