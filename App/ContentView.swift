import SwiftUI

struct ContentView: View {
  @Environment(TVStore.self) private var store
  @Environment(AppLock.self) private var lock
  @Environment(LocalNetwork.self) private var network
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    @Bindable var store = store
    Group {
      // In the content's place rather than over it, which closes any open sheet.
      if lock.isLocked {
        LockView()
      } else if store.tvs.isEmpty {
        WelcomeView()
      } else {
        TabView {
          Tab("Remote", systemImage: "av.remote.fill") { RemoteView() }
          Tab("Apps", systemImage: "square.grid.2x2.fill") { AppsView() }
          Tab("Adjust", systemImage: "slider.horizontal.3") { AdjustView() }
          Tab("Status", systemImage: "gauge.with.dots.needle.50percent") { StatusView() }
          Tab("More", systemImage: "ellipsis") { MoreView() }
            .badge(store.availableUpdate == nil ? 0 : 1)
        }
      }
    }
    .task(id: PollKey(tv: store.selectedID, active: isInUse)) {
      guard isInUse else { return }
      network.ask()
      await store.poll()
    }
    .onChange(of: scenePhase) { _, phase in lock.phaseChanged(to: phase) }
    .alert("The TV didn’t do that", isPresented: Binding(get: { store.failure != nil }, set: { if !$0 { store.failure = nil } })) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(store.failure ?? "")
    }
  }

  private var isInUse: Bool { scenePhase == .active && !lock.isLocked }

  private struct PollKey: Hashable {
    var tv: UUID?
    var active: Bool
  }
}
