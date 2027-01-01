import SwiftUI

/// Serra's own settings and what it is. The TV's are in More.
struct SettingsView: View {
  @Environment(AppLock.self) private var lock

  var body: some View {
    Form {
      Section {
        Toggle(isOn: Binding(get: { lock.isOn }, set: { on in Task { await lock.set(on) } })) {
          Label("Require \(lock.method.name)", systemImage: lock.method.symbol)
        }
      } header: {
        Text("Security")
      } footer: {
        if let problem = lock.problem {
          Text(problem).foregroundStyle(.red)
        } else {
          Text("Asked when Serra opens, and after more than a minute away. Your iPhone’s passcode works too. The widget works without it.")
        }
      }

      AboutSection()
    }
    .navigationTitle("Settings")
    .navigationBarTitleDisplayMode(.inline)
  }
}
