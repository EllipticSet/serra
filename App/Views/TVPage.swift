import SwiftUI

/// A page drawn from one of Glasshouse's own paths. Where the TV's version
/// doesn't have it, the web dashboard's page takes its place.
struct TVPage<Content: View>: View {
  @Environment(TVStore.self) private var store
  let title: LocalizedStringKey
  /// The web dashboard's tab for the same thing.
  let tab: String
  let path: String
  /// Reads again this often while on screen, where the readings move.
  var every: Duration?
  /// Whether the answer has nothing to show, as where the TV lacks it.
  var isEmpty: (JSON) -> Bool = { _ in false }
  @Binding var answer: JSON?
  @ViewBuilder var content: (JSON) -> Content
  @State private var problem: String?
  @State private var isMissing = false

  var body: some View {
    if isMissing {
      DashboardView(tab: tab, title: title)
    } else {
      Group {
        if let answer {
          content(answer).refreshable { await load() }
        } else if let problem {
          ContentUnavailableView {
            Label("Couldn’t Load This Page", systemImage: "exclamationmark.triangle.fill")
          } description: {
            Text(problem)
          } actions: {
            Button("Try Again") {
              self.problem = nil
              Task { await load() }
            }
            .buttonStyle(.borderedProminent)
          }
        } else {
          ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .task {
        await load()
        while let every, !Task.isCancelled {
          try? await Task.sleep(for: every)
          if !Task.isCancelled { await load() }
        }
      }
    }
  }

  private func load() async {
    guard let client = store.client else { return }
    do {
      let new = try await client.get(path, timeout: 20)
      if new["ok"].bool == false { throw TVError.refused(new["error"].string) }
      if isEmpty(new) { isMissing = true } else { answer = new }
      problem = nil
    } catch is CancellationError {
    } catch TVError.notOffered, TVError.notGlasshouse {
      isMissing = true
    } catch {
      problem = error.localizedDescription
    }
  }
}

/// The way to the rest of a page's settings, on the web dashboard.
struct DashboardLink: View {
  let label: LocalizedStringKey
  let tab: String
  let title: LocalizedStringKey

  var body: some View {
    NavigationLink { PerTV { DashboardView(tab: tab, title: title) } } label: { Label(label, systemImage: "safari") }
  }
}

/// An image kept on the TV, or something else where it has none.
struct TVImage<Fallback: View>: View {
  @Environment(TVStore.self) private var store
  let address: String?
  var corner: CGFloat = 0
  /// Colors an icon from Serra's gallery; other images keep their own colors.
  var iconStyle = AnyShapeStyle(.tint)
  @ViewBuilder var fallback: Fallback
  @State private var image: UIImage?
  /// Whether the iPhone doesn't have it, so that the fallback doesn't flash
  /// before one that does.
  @State private var isMissing = false

  private var known: TVPictures.Saved? {
    guard let address, let tv = store.selectedID else { return nil }
    return TVPictures.known(address, of: tv)
  }

  var body: some View {
    Group {
      // Those in memory first, so that a tile picked up has its picture at once.
      if address != nil, let image = known?.image ?? image {
        Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: corner)).foregroundStyle(iconStyle)
      } else {
        fallback.opacity(address == nil || isMissing ? 1 : 0)
      }
    }
    .accessibilityHidden(true)
    .task(id: address) {
      var saved = known
      image = saved?.image
      isMissing = false
      guard let address, let client = store.client, let tv = store.selectedID else { return }
      if saved == nil {
        saved = await TVPictures.saved(address, of: tv)
        guard !Task.isCancelled else { return }
        image = saved?.image
        isMissing = saved == nil
      }
      if saved?.isFresh != true, let loaded = await TVPictures.load(address, of: tv, from: client), !Task.isCancelled { image = loaded }
    }
  }
}

/// The icons of Serra's gallery, as the TV keeps them: pictures in one green,
/// by which they are known again and drawn in the app's own colors.
enum IconPicture {
  /// The accent color's lighter variant, which stands out on the TV's dark pages.
  private static let color: [UInt8] = [71, 212, 156]

  static func png(of symbol: String) -> Data? {
    let side = 360.0, room = side * 0.75
    let green = UIColor(red: Double(color[0]) / 255, green: Double(color[1]) / 255, blue: Double(color[2]) / 255, alpha: 1)
    guard let image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 200))?
      .withTintColor(green, renderingMode: .alwaysOriginal) else { return nil }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    format.preferredRange = .standard
    let scale = min(room / image.size.width, room / image.size.height)
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { _ in
      image.draw(in: CGRect(origin: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), size: size))
    }
  }

  /// Lets the app color the image if it is one of the gallery's.
  static func tintable(_ image: UIImage) -> UIImage {
    let side = 120
    guard let source = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
    // Smoothing would change the color near the edges.
    context.interpolationQuality = .none
    context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
    guard let data = context.data else { return image }
    let bytes = UnsafeRawBufferPointer(start: data, count: side * side * 4)
    var solid = 0, clear = 0
    for start in stride(from: 0, to: bytes.count, by: 4) {
      let alpha = bytes[start + 3]
      if alpha == 0 { clear += 1 }
      guard alpha > 250 else { continue }
      solid += 1
      for channel in 0..<3 where abs(Int(bytes[start + channel]) - Int(color[channel])) > 6 { return image }
    }
    return solid > 0 && clear > side * side / 4 ? image.withRenderingMode(.alwaysTemplate) : image
  }
}
