import SwiftUI

struct LockView: View {
  @Environment(AppLock.self) private var lock
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    ContentUnavailableView {
      Label("Serra Is Locked", systemImage: lock.method.symbol)
    } description: {
      if let problem = lock.problem { Text(problem) }
    } actions: {
      Button("Unlock") { Task { await lock.unlock() } }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
    .clearOfFold()
    .task(id: scenePhase) {
      if scenePhase == .active { await lock.unlockOnArrival() }
    }
  }
}
