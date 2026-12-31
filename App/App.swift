import SwiftUI

@main
struct AppDefinition: App {
  @State private var store = TVStore()
  @State private var lock = AppLock()
  @State private var network = LocalNetwork()

  var body: some Scene {
    WindowGroup {
      ContentView()
        .environment(store)
        .environment(lock)
        .environment(network)
    }
  }
}
