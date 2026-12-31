import SwiftUI

@main
struct AppDefinition: App {
  @State private var store = TVStore()
  @State private var lock = AppLock()
  @State private var network = LocalNetwork()
  @State private var update = AppUpdate()

  var body: some Scene {
    WindowGroup {
      ContentView()
        .environment(store)
        .environment(lock)
        .environment(network)
        .environment(update)
    }
    .backgroundTask(.appRefresh(AppUpdate.task)) { await update.runInBackground() }
  }
}
