import CryptoKit
import UIKit

/// The pictures a TV has given: app icons, inputs' pictures and channel logos.
/// They are kept on the iPhone too, so that they are there as soon as Serra
/// opens. iOS may delete them when it needs room.
enum TVPictures {
  /// How long one is used before asking the TV for it again.
  private static let fresh: TimeInterval = 24 * 60 * 60
  private static let memory = NSCache<NSString, Saved>()

  final class Saved: Sendable {
    let image: UIImage
    /// When the TV gave it.
    private let date: Date

    var isFresh: Bool { abs(date.timeIntervalSinceNow) < fresh }

    init(image: UIImage, date: Date) {
      self.image = image
      self.date = date
    }
  }

  /// The one in memory, if any.
  static func known(_ address: String, of tv: UUID) -> Saved? {
    memory.object(forKey: key(address, tv))
  }

  /// The one kept on the iPhone, if any.
  @concurrent static func saved(_ address: String, of tv: UUID) async -> Saved? {
    let file = file(address, tv)
    guard let data = try? Data(contentsOf: file), let image = image(from: data) else { return nil }
    let date = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
    let saved = Saved(image: image, date: date ?? .distantPast)
    memory.setObject(saved, forKey: key(address, tv))
    return saved
  }

  /// The one the TV has now.
  @concurrent static func load(_ address: String, of tv: UUID, from client: TVClient) async -> UIImage? {
    guard let data = await client.image(at: address), !Task.isCancelled, let image = image(from: data) else { return nil }
    memory.setObject(Saved(image: image, date: .now), forKey: key(address, tv))
    // The demo's are gone once Serra closes.
    if client.demo == nil {
      try? FileManager.default.createDirectory(at: folder(tv), withIntermediateDirectories: true)
      try? data.write(to: file(address, tv), options: .atomic)
    }
    return image
  }

  static func forget(_ tv: UUID) {
    memory.removeAllObjects()
    try? FileManager.default.removeItem(at: folder(tv))
  }

  private static func image(from data: Data) -> UIImage? {
    UIImage(data: data).map(IconPicture.tintable)
  }

  private static func key(_ address: String, _ tv: UUID) -> NSString { "\(tv)\(address)" as NSString }

  private static func folder(_ tv: UUID) -> URL {
    URL.cachesDirectory.appending(path: "Pictures/\(tv)", directoryHint: .isDirectory)
  }

  private static func file(_ address: String, _ tv: UUID) -> URL {
    let name = SHA256.hash(data: Data(address.utf8)).map { String(format: "%02x", $0) }.joined()
    return folder(tv).appending(path: name, directoryHint: .notDirectory)
  }
}
