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
  @ViewBuilder var fallback: Fallback
  @State private var image: UIImage?

  var body: some View {
    Group {
      if let image, address != nil {
        Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: corner))
      } else {
        fallback
      }
    }
    .accessibilityHidden(true)
    .task(id: address) {
      image = nil
      guard let address, let client = store.client, let tv = store.selectedID else { return }
      let key = "\(tv)\(address)" as NSString
      if let known = TVImageCache.images.object(forKey: key) {
        image = known
      } else if let data = await client.image(at: address), let loaded = UIImage(data: data), !Task.isCancelled {
        TVImageCache.images.setObject(loaded, forKey: key)
        image = loaded
      }
    }
  }
}

private enum TVImageCache {
  static let images = NSCache<NSString, UIImage>()
}
