import SwiftUI
import WebKit

/// One tab of the TV's own web dashboard, already signed in.
struct DashboardView: View {
  @Environment(TVStore.self) private var store
  let tab: String
  let title: LocalizedStringKey
  @State private var isLoading = true
  @State private var problem: String?
  @State private var attempt = 0

  var body: some View {
    Group {
      if let client = store.client, client.demo == nil {
        DashboardWebView(client: client, tab: tab, isLoading: $isLoading, problem: $problem)
          .id(attempt)
          .ignoresSafeArea(edges: .bottom)
          .overlay {
            if let problem {
              ContentUnavailableView {
                Label("Couldn’t Open the Dashboard", systemImage: "wifi.exclamationmark")
              } description: {
                Text(problem)
              } actions: {
                Button("Try Again") { reload() }.buttonStyle(.borderedProminent)
              }
              .background(.background)
            } else if isLoading {
              ProgressView()
            }
          }
      } else {
        ContentUnavailableView("Not in the Demo", systemImage: "tv.slash",
                               description: Text("These pages come from the TV itself. Add your TV to open them."))
      }
    }
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      Button("Reload", systemImage: "arrow.clockwise") { reload() }
        .disabled(store.client?.demo != nil)
    }
  }

  private func reload() {
    problem = nil
    isLoading = true
    attempt += 1
  }
}

private struct DashboardWebView: UIViewRepresentable {
  let client: TVClient
  let tab: String
  @Binding var isLoading: Bool
  @Binding var problem: String?

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeUIView(context: Context) -> WKWebView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.allowsInlineMediaPlayback = true
    let web = WKWebView(frame: .zero, configuration: config)
    web.navigationDelegate = context.coordinator
    web.uiDelegate = context.coordinator
    web.isOpaque = false
    web.backgroundColor = .systemBackground
    // Kept off the page's address, where the dashboard's own scripts would share it.
    if let key = client.credentials.signInKey, let cookie = HTTPCookie(properties: [
      .name: TVClient.signInCookie, .value: key, .domain: client.host, .path: "/",
    ]) {
      config.websiteDataStore.httpCookieStore.setCookie(cookie) { load(web) }
    } else {
      load(web)
    }
    return web
  }

  func updateUIView(_ web: WKWebView, context: Context) {}

  private func load(_ web: WKWebView) {
    var query = ["tab": tab, "lang": TVClient.language]
    if let token = client.credentials.token { query["k"] = token }
    if let url = client.url("/", query: query) { web.load(URLRequest(url: url, timeoutInterval: 20)) }
  }

  final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let parent: DashboardWebView
    init(_ parent: DashboardWebView) { self.parent = parent }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { parent.isLoading = false }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail(error) }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail(error) }

    private func fail(_ error: Error) {
      // Cancelled, or handed to Safari instead (WebKit's "frame load interrupted").
      let code = (error as NSError).code
      guard code != NSURLErrorCancelled, code != 102 else { return }
      parent.isLoading = false
      parent.problem = error.localizedDescription
    }

    /// Links away from the TV, such as the guide, open in Safari.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
      guard let url = action.request.url, action.targetFrame?.isMainFrame != false,
            ["http", "https"].contains(url.scheme), url.host() != parent.client.host else { return .allow }
      await UIApplication.shared.open(url)
      return .cancel
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
      if let url = action.request.url, url.host() == parent.client.host { webView.load(action.request) }
      return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
      let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
      alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in completionHandler() })
      show(alert, from: webView) { completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
      let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
      alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in completionHandler(false) })
      alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in completionHandler(true) })
      show(alert, from: webView) { completionHandler(false) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
      let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
      alert.addTextField { $0.text = defaultText }
      alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in completionHandler(nil) })
      alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in completionHandler(alert.textFields?.first?.text) })
      show(alert, from: webView) { completionHandler(nil) }
    }

    private func show(_ alert: UIAlertController, from webView: WKWebView, otherwise: () -> Void) {
      var top = webView.window?.rootViewController
      while let next = top?.presentedViewController { top = next }
      if let top { top.present(alert, animated: true) } else { otherwise() }
    }
  }
}
