import SwiftUI

/// Serra's own version, its updates and where it comes from.
struct AboutSection: View {
  @Environment(AppUpdate.self) private var update

  var body: some View {
    Section {
      LabeledContent {
        Text(verbatim: AppUpdate.build > 0 ? "\(AppUpdate.version) (\(AppUpdate.build))" : AppUpdate.version)
      } label: {
        Label("Version", systemImage: "info.circle.fill")
      }
      if let release = update.available {
        Link(destination: release.page) {
          LabeledContent {
            Text(verbatim: release.name)
          } label: {
            Label("Get the New Version", systemImage: "arrow.down.circle.fill")
          }
        }
      }
      Toggle(isOn: Binding(get: { update.isOn }, set: { on in Task { await update.set(on) } })) {
        Label("Check for Updates", systemImage: "bell.badge.fill")
      }
      if update.isOn, update.isSilenced { OpenSettingsButton() }
      Button { Task { await update.check() } } label: {
        LabeledContent {
          if update.isChecking { ProgressView() }
        } label: {
          Label("Check Now", systemImage: "arrow.clockwise")
        }
      }
      .disabled(update.isChecking)
    } header: {
      Text("About Serra")
    } footer: {
      VStack(alignment: .leading, spacing: 6) {
        if let problem = update.problem {
          Text(problem).foregroundStyle(.red)
        } else if let last = update.lastCheck, update.available == nil {
          Text("You have the latest version. Last checked \(last.formatted(.relative(presentation: .named))).")
        }
        if update.isOn, update.isSilenced {
          Text("Notifications are off for Serra, so a new version shows only here. You can allow them in Settings.")
        } else {
          Text("When this is on, Serra asks GitHub about once a day and notifies you of a new version. Nothing about you or your TV is sent.")
        }
      }
    }

    Section {
      Link(destination: AppUpdate.repository) {
        Label("Serra on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
      }
      Link(destination: AppUpdate.repository.appending(path: "issues")) {
        Label("Report a Problem", systemImage: "exclamationmark.bubble.fill")
      }
      Link(destination: AppUpdate.repository.appending(path: "blob/main/LICENSE")) {
        LabeledContent {
          Text(verbatim: "Apache 2.0")
        } label: {
          Label("License", systemImage: "doc.text.fill")
        }
      }
    }
  }
}
