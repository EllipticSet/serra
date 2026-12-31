import SwiftUI

@main
struct AppDefinition: App {
  @State private var store = TVStore()
  @State private var lock = AppLock()

  var body: some Scene {
    WindowGroup {
      ContentView()
        .environment(store)
        .environment(lock)
    }
  }
}
