import SwiftUI

/// Shows its content while the TV answers, and otherwise what is wrong and
/// the way out of it.
struct WhenConnected<Content: View>: View {
  @Environment(TVStore.self) private var store
  @Environment(LocalNetwork.self) private var network
  @ViewBuilder var content: Content
  @State private var isSigningIn = false

  var body: some View {
    switch store.phase {
    case .online:
      content
    case .connecting:
      ProgressView("Connecting…").clearOfFold()
    case .unreachable:
      ContentUnavailableView {
        Label("Can’t Reach the TV", systemImage: "wifi.exclamationmark")
      } description: {
        Text("Check that it’s on, that your iPhone is on the same network, and that Serra may use the local network in Settings › Privacy & Security. A TV that is fully off can’t be switched on from here.")
      } actions: {
        Button("Try Again") { Task { await store.refresh() } }
          .buttonStyle(.borderedProminent)
        if network.isDenied { OpenSettingsButton() }
      }
      .clearOfFold()
    case .passwordNeeded, .tokenNeeded:
      ContentUnavailableView {
        Label("This TV Is Locked", systemImage: "lock.fill")
      } description: {
        Text(store.phase == .passwordNeeded ? "Sign in with the password set on its dashboard." : "Enter the token from its config.json.")
      } actions: {
        Button("Unlock") { isSigningIn = true }
          .buttonStyle(.borderedProminent)
      }
      .clearOfFold()
      .sheet(isPresented: $isSigningIn) { UnlockView(asksForToken: store.phase == .tokenNeeded) }
    }
  }
}

struct UnlockView: View {
  @Environment(TVStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  let asksForToken: Bool
  @State private var secret = ""
  @State private var problem: String?
  @State private var isBusy = false
  @FocusState private var isFocused: Bool

  var body: some View {
    NavigationStack {
      Form {
        Section {
          SecureField(asksForToken ? "Token" : "Password", text: $secret)
            .textContentType(.password)
            .focused($isFocused)
            .submitLabel(.go)
            .onSubmit(unlock)
        } footer: {
          if let problem {
            Text(problem).foregroundStyle(.red)
          } else if !asksForToken {
            Text("The password travels unencrypted over your home network, as with the web dashboard. Serra doesn’t keep it.")
          }
        }
      }
      .navigationTitle("Unlock TV")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Unlock", systemImage: "checkmark", action: unlock)
            .disabled(secret.isEmpty || isBusy)
        }
      }
      .onAppear { isFocused = true }
    }
    .presentationDetents([.medium, .large])
  }

  private func unlock() {
    guard !secret.isEmpty, !isBusy else { return }
    isBusy = true
    Task {
      defer { isBusy = false }
      do {
        if asksForToken {
          try await store.useToken(secret.trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
          try await store.signIn(password: secret)
        }
        await store.refresh()
        dismiss()
      } catch TVError.tokenNeeded {
        problem = String(localized: "That token isn’t right.")
      } catch {
        problem = error.localizedDescription
      }
    }
  }
}

/// Starts its content afresh when another TV is chosen, so a page left open
/// never shows one TV's state while acting on another.
struct PerTV<Content: View>: View {
  @Environment(TVStore.self) private var store
  @ViewBuilder var content: Content

  var body: some View { content.id(store.selectedID) }
}

/// The TV in use, and the way to another, in a screen's toolbar.
struct TVMenu: View {
  @Environment(TVStore.self) private var store
  @Binding var isAdding: Bool

  var body: some View {
    Menu {
      Picker("TV", selection: Binding(get: { store.selectedID }, set: { id in
        if let tv = store.tvs.first(where: { $0.id == id }) { store.select(tv) }
      })) {
        ForEach(store.tvs) { Text($0.name).tag(Optional($0.id)) }
      }
      Divider()
      Button("Add TV…", systemImage: "plus") { isAdding = true }
    } label: {
      Label("Choose TV", systemImage: "tv")
    }
  }
}
