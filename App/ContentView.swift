import SwiftUI

struct ContentView: View {
  @Environment(TVStore.self) private var store
  @Environment(AppLock.self) private var lock
  @Environment(LocalNetwork.self) private var network
  @Environment(AppUpdate.self) private var update
  @Environment(\.scenePhase) private var scenePhase
  @State private var screen = Screen.remote
  /// Whether More has yet to open Glasshouse Update.
  @State private var opensUpdate = false

  private enum Screen: CaseIterable {
    case remote, apps, adjust, status, more

    var label: some View {
      switch self {
      case .remote: Label("Remote", systemImage: "av.remote.fill")
      case .apps: Label("Apps", systemImage: "square.grid.2x2.fill")
      case .adjust: Label("Adjust", systemImage: "slider.horizontal.3")
      case .status: Label("Status", systemImage: "gauge.with.dots.needle.50percent")
      // The ellipsis is left to the system's own overflow menu.
      case .more: Label("More", systemImage: "gearshape.fill")
      }
    }
  }

  var body: some View {
    @Bindable var store = store
    Group {
      // In the content's place rather than over it, which closes any open sheet.
      if lock.isLocked {
        LockView()
      } else if store.tvs.isEmpty {
        WelcomeView()
      } else {
        Tabs(screen: $screen) { screen in
          guard screen == .more else { return 0 }
          return (store.availableUpdate == nil ? 0 : 1) + (update.available == nil ? 0 : 1)
        } label: { screen in
          screen.label
        } content: { screen in
          switch screen {
          case .remote: RemoteView()
          case .apps: AppsView()
          case .adjust: AdjustView()
          case .status: StatusView()
          case .more: MoreView(opensUpdate: $opensUpdate)
          }
        }
        .environment(\.opensUpdate, $opensUpdate)
        .onChange(of: opensUpdate) { _, opens in if opens { screen = .more } }
      }
    }
    .task(id: PollKey(tv: store.selectedID, active: isInUse)) {
      guard isInUse else { return }
      network.ask()
      await store.poll()
    }
    .onChange(of: scenePhase) { _, phase in lock.phaseChanged(to: phase) }
    .onChange(of: scenePhase, initial: true) { _, phase in Task { await update.phaseChanged(to: phase) } }
    .onChange(of: store.hasUpdateWaiting, initial: true) { _, waits in
      if let waits { Task { await update.glasshouseUpdate(waits: waits) } }
    }
    // Here rather than on its page, which may no longer be the one open.
    .sensoryFeedback(trigger: store.install?.step) { _, step in
      switch step {
      case .downloading: .impact(weight: .light)
      case .done: .success
      default: nil
      }
    }
    .sensoryFeedback(trigger: store.failure) { _, failure in failure == nil ? nil : .error }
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
