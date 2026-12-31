import SwiftUI

struct WelcomeView: View {
  @Environment(TVStore.self) private var store
  @State private var isAdding = false
  @ScaledMetric(relativeTo: .largeTitle) private var symbolSize = 64

  var body: some View {
    Halves {
      buttons.frame(maxHeight: .infinity)
    } context: {
      ViewThatFits(in: .vertical) {
        introduction
        ScrollView { introduction }
      }
      .frame(maxHeight: .infinity)
    } single: {
      ScrollView { introduction.padding(.top, 80) }
        .safeAreaInset(edge: .bottom) { buttons.padding(.bottom, 12) }
    }
    .sheet(isPresented: $isAdding) { AddTVView() }
  }

  private var introduction: some View {
    VStack(spacing: 20) {
      Image(systemName: "av.remote.fill")
        .font(.system(size: symbolSize))
        .foregroundStyle(.tint)
        .accessibilityHidden(true)
      Text("Your TV, in your hand")
        .font(.largeTitle.bold())
      Text("Serra controls a rooted LG TV that runs Glasshouse, straight over your home network. No account, no cloud.")
        .foregroundStyle(.secondary)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .padding(.horizontal, 28)
  }

  private var buttons: some View {
    VStack(spacing: 12) {
      Button { isAdding = true } label: {
        Text("Add Your TV").frame(maxWidth: .infinity)
      }
      .buttonStyle(.glassProminent)
      Button { store.add(.demo()) } label: {
        Text("Try Without a TV").frame(maxWidth: .infinity)
      }
      .buttonStyle(.glass)
    }
    .controlSize(.large)
    .frame(maxWidth: 460)
    .frame(maxWidth: .infinity)
    .padding(.horizontal, 28)
  }
}

struct AddTVView: View {
  @Environment(TVStore.self) private var store
  @Environment(LocalNetwork.self) private var network
  @Environment(\.dismiss) private var dismiss
  @State private var found: [FoundTV] = []
  @State private var isScanning = false
  @State private var scanID = 0
  @State private var address = ""
  @State private var isChecking = false
  @State private var problem: String?

  var body: some View {
    NavigationStack {
      Form {
        Section {
          ForEach(found) { tv in
            Button { store.add(SavedTV(name: tv.name ?? tv.host, host: tv.host, port: tv.port)); dismiss() } label: {
              HStack {
                Label {
                  VStack(alignment: .leading) {
                    Text(tv.name ?? String(localized: "Locked TV")).foregroundStyle(.primary)
                    Text(tv.version.map { "\(tv.host) · Glasshouse \($0)" } ?? tv.host)
                      .font(.subheadline).foregroundStyle(.secondary)
                  }
                } icon: {
                  Image(systemName: "tv")
                }
                Spacer()
                Image(systemName: tv.locked ? "lock.fill" : "plus.circle.fill")
                  .foregroundStyle(tv.locked ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                  .accessibilityLabel(tv.locked ? Text("Asks for a password or token") : Text("Add"))
              }
              .contentShape(.rect)
            }
            .buttonStyle(.plain)
          }
          if isScanning {
            HStack(spacing: 12) {
              ProgressView()
              Text("Looking for TVs…").foregroundStyle(.secondary)
            }
          } else {
            Button("Search Again", systemImage: "arrow.clockwise") { scanID += 1 }
            if network.isDenied { OpenSettingsButton() }
          }
        } header: {
          Text("On This Network")
        } footer: {
          if !isScanning, found.isEmpty {
            Text("No TV found. Check that it’s on, that Glasshouse is running, and that Serra may use the local network in Settings › Privacy & Security.")
          }
        }

        Section {
          TextField("192.168.1.50", text: $address)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.go)
            .onSubmit(check)
            .accessibilityLabel("TV address")
          Button(action: check) {
            HStack {
              Text("Connect")
              if isChecking { Spacer(); ProgressView() }
            }
          }
          .disabled(TVAddress(address) == nil || isChecking)
        } header: {
          Text("Or Type Its Address")
        } footer: {
          if let problem {
            Text(problem).foregroundStyle(.red)
          } else {
            Text("You can also paste the dashboard’s link. If it holds a token, Serra keeps it in the keychain.")
          }
        }
      }
      .navigationTitle("Add TV")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
      }
      .task(id: scanID) {
        found = []
        isScanning = true
        for await tv in TVDiscovery.scan() where !found.contains(tv) { found.append(tv) }
        if !Task.isCancelled { isScanning = false }
      }
    }
  }

  private func check() {
    guard let target = TVAddress(address), !isChecking else { return }
    isChecking = true
    problem = nil
    Task {
      defer { isChecking = false }
      let credentials = TVCredentials(token: target.token)
      let client = TVClient(host: target.host, port: target.port, credentials: credentials)
      var name = target.host
      do {
        guard try await client.get("/api/caps")["version"].string != nil else { throw TVError.notGlasshouse }
        if let reported = try? await client.get("/api/stats", timeout: 10)["device"]["name"].string { name = reported }
      } catch TVError.passwordNeeded {
        // Added now, and asked for once it opens.
      } catch TVError.tokenNeeded where target.token == nil {
      } catch {
        problem = error.localizedDescription
        return
      }
      store.add(SavedTV(name: name, host: target.host, port: target.port), credentials: credentials)
      dismiss()
    }
  }
}
