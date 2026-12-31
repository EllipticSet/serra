import SwiftUI

struct RemoteView: View {
  @Environment(TVStore.self) private var store
  @Environment(\.horizontalSizeClass) private var horizontalSize
  @Environment(\.verticalSizeClass) private var verticalSize
  @AppStorage("remoteUsesTouchpad") private var usesTouchpad = false
  @State private var isAdding = false
  @State private var isTyping = false
  @State private var showsMoreKeys = false
  @State private var presses = 0

  var body: some View {
    NavigationStack {
      WhenConnected {
        ScrollView {
          VStack(spacing: 14) {
            UpdateNotice()
            nowShowing
            if store.isAwake { inputs }
            if isWide {
              HStack(spacing: 32) {
                surface
                keys
              }
            } else {
              surface
              keys
            }
          }
          .frame(maxWidth: isWide ? 860 : 460)
          .frame(maxWidth: .infinity)
          .padding(.horizontal, 20)
          .padding(.bottom, 24)
          .disabled(!store.canControl)
        }
        .scrollBounceBehavior(.basedOnSize)
      }
      .navigationTitle(store.selected?.name ?? "")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) { TVMenu(isAdding: $isAdding) }
        ToolbarItem(placement: .topBarTrailing) { powerButton }
      }
      .sheet(isPresented: $isAdding) { AddTVView() }
      .sheet(isPresented: $isTyping) { KeyboardSheet() }
      .sheet(isPresented: $showsMoreKeys) { MoreKeysSheet() }
      .sensoryFeedback(.impact(weight: .light), trigger: presses)
    }
  }

  private var isWide: Bool { horizontalSize == .regular || verticalSize == .compact }

  private var keys: some View {
    VStack(spacing: 14) {
      navigation
      rockers
      playback
    }
  }

  private func press(_ key: String) {
    presses += 1
    store.key(key)
  }

  private var powerButton: some View {
    Button("Power", systemImage: "power") {
      presses += 1
      store.run(store.isAwake ? "powerOff" : "powerOn")
    }
    .tint(store.isAwake ? .red : .accentColor)
    .disabled(!store.canPower)
    .accessibilityLabel(store.isAwake ? "Switch Off" : "Switch On")
  }

  private var nowShowing: some View {
    VStack(spacing: 2) {
      Text("On Screen").font(.footnote).foregroundStyle(.secondary)
      Text(store.nowShowing).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
      if store.isScreenOff {
        Button("Turn Screen On") { store.run("screenOn") }.buttonStyle(.bordered).padding(.top, 6)
      }
    }
    .accessibilityElement(children: .contain)
    .padding(.top, 4)
  }

  private var inputs: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        ForEach(store.inputs) { input in
          let isOn = store.isShowing(input)
          Button {
            presses += 1
            store.open(input)
          } label: {
            HStack(spacing: 8) {
              if input.picture != nil {
                TVImage(address: input.picture, corner: 4) { Color.clear }.frame(width: 22, height: 22)
              }
              Text(input.title).font(.subheadline.weight(.medium)).lineLimit(1)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(minHeight: 44)
            .foregroundStyle(isOn ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
            .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary), in: .capsule)
            .contentShape(.capsule)
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(isOn ? .isSelected : [])
        }
      }
    }
    .scrollIndicators(.hidden)
    // Kept clear of the bar beside the content on iPhone Duo.
    .clipShape(.rect(cornerRadius: Metrics.corner))
  }

  @ViewBuilder private var surface: some View {
    let hasPointer = store.caps["pointer"].isTrue
    VStack(spacing: 14) {
      if hasPointer {
        Picker("Control", selection: $usesTouchpad) {
          Text("Buttons").tag(false)
          Text("Touchpad").tag(true)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 260)
      }
      if hasPointer, usesTouchpad {
        Touchpad(link: store.pointer) { presses += 1 }
          .frame(height: 214)
      } else {
        DirectionPad(press: press)
          .frame(width: 214, height: 214)
      }
    }
  }

  private var navigation: some View {
    HStack(spacing: 14) {
      RemoteKey("Back", systemImage: "arrow.uturn.backward") { press("back") }
      RemoteKey("Home", systemImage: "house.fill") { press("home") }
      RemoteKey("Settings", systemImage: "gearshape.fill") { press("settings") }
      RemoteKey("Keyboard", systemImage: "keyboard") { isTyping = true }
    }
  }

  private var rockers: some View {
    HStack(spacing: 14) {
      Rocker(title: store.volume.map { "\(Int($0))" } ?? String(localized: "Vol"),
             up: ("Volume Up", "plus"), down: ("Volume Down", "minus")) { step in
        presses += 1
        store.run("volumeStep", .number(Double(step)), quiet: true)
      }
      VStack(spacing: 14) {
        RemoteKey(store.isMuted ? "Unmute" : "Mute", systemImage: store.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                  isOn: store.isMuted) {
          presses += 1
          store.run("mute", .bool(!store.isMuted), hold: "muted")
        }
        RemoteKey("More Keys", systemImage: "circle.grid.3x3.fill") { showsMoreKeys = true }
      }
      Rocker(title: String(localized: "Ch"), up: ("Channel Up", "chevron.up"), down: ("Channel Down", "chevron.down")) { step in
        presses += 1
        store.run("channel", step > 0 ? "up" : "down", quiet: true)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private var playback: some View {
    HStack(spacing: 14) {
      RemoteKey("Rewind", systemImage: "backward.fill") { media("rewind") }
      RemoteKey("Play or Pause", systemImage: "playpause.fill") { media("playPause") }
      RemoteKey("Stop", systemImage: "stop.fill") { media("stop") }
      RemoteKey("Fast Forward", systemImage: "forward.fill") { media("fastForward") }
    }
  }

  private func media(_ command: String) {
    presses += 1
    store.run("playback", .string(command), quiet: true)
  }
}

/// Shared by every key, tile and card.
enum Metrics {
  static let corner: CGFloat = 20
}

/// One of the remote's keys.
struct RemoteKey: View {
  let title: LocalizedStringKey
  let systemImage: String
  var isOn = false
  let action: () -> Void

  init(_ title: LocalizedStringKey, systemImage: String, isOn: Bool = false, action: @escaping () -> Void) {
    self.title = title
    self.systemImage = systemImage
    self.isOn = isOn
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .font(.title3)
        .frame(maxWidth: .infinity, minHeight: 52)
        .foregroundStyle(isOn ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
        .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary), in: .rect(cornerRadius: Metrics.corner))
        .contentShape(.rect(cornerRadius: Metrics.corner))
    }
    .buttonStyle(PressedStyle())
    .accessibilityLabel(title)
  }
}

struct PressedStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(isEnabled ? (configuration.isPressed ? 0.55 : 1) : 0.4)
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
      .animation(.spring(duration: 0.2), value: configuration.isPressed)
  }
}

private struct Rocker: View {
  let title: String
  let up: (LocalizedStringKey, String)
  let down: (LocalizedStringKey, String)
  let step: (Int) -> Void

  var body: some View {
    VStack(spacing: 0) {
      half(up, 1)
      Text(title).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
        .accessibilityHidden(true)
      half(down, -1)
    }
    // As tall as the two keys beside it, however large the text.
    .frame(maxWidth: .infinity, minHeight: 118, maxHeight: .infinity)
    .background(.fill.tertiary, in: .rect(cornerRadius: Metrics.corner))
  }

  private func half(_ side: (LocalizedStringKey, String), _ amount: Int) -> some View {
    Button { step(amount) } label: {
      Image(systemName: side.1).font(.title3.weight(.semibold))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
    }
    .buttonStyle(PressedStyle())
    .buttonRepeatBehavior(.enabled)
    .accessibilityLabel(side.0)
  }
}

private struct DirectionPad: View {
  let press: (String) -> Void

  var body: some View {
    ZStack {
      Circle().fill(.fill.tertiary)
      arrow("Up", "chevron.up", "up", .top)
      arrow("Down", "chevron.down", "down", .bottom)
      arrow("Left", "chevron.left", "left", .leading)
      arrow("Right", "chevron.right", "right", .trailing)
      Button { press("ok") } label: {
        Text(verbatim: "OK").font(.title2.weight(.semibold))
          .frame(width: 84, height: 84)
          .background(.background, in: .circle)
          .contentShape(.circle)
      }
      .buttonStyle(PressedStyle())
    }
    // The directions are the TV's, whichever way the language reads.
    .environment(\.layoutDirection, .leftToRight)
  }

  private func arrow(_ title: LocalizedStringKey, _ symbol: String, _ key: String, _ edge: Alignment) -> some View {
    Button { press(key) } label: {
      Image(systemName: symbol).font(.title2.weight(.semibold))
        .frame(width: 64, height: 64)
        .contentShape(.rect)
    }
    .buttonStyle(PressedStyle())
    .buttonRepeatBehavior(.enabled)
    .accessibilityLabel(title)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
  }
}

private struct Touchpad: View {
  let link: PointerLink?
  let tapped: () -> Void
  @State private var last: CGSize = .zero
  @State private var lastScroll: CGFloat = 0

  var body: some View {
    HStack(spacing: 10) {
      RoundedRectangle(cornerRadius: Metrics.corner)
        .fill(.fill.tertiary)
        .overlay {
          Text("Drag to move, tap to click")
            .font(.footnote).foregroundStyle(.secondary)
        }
        .contentShape(.rect(cornerRadius: Metrics.corner))
        .highPriorityGesture(
          DragGesture(minimumDistance: 2)
            .onChanged { drag in
              let dx = drag.translation.width - last.width, dy = drag.translation.height - last.height
              last = drag.translation
              // Quicker drags go further, as on a trackpad.
              let gain = 1.6 + min(2.4, hypot(dx, dy) / 8)
              link?.move(dx * gain, dy * gain)
            }
            .onEnded { _ in last = .zero }
        )
        .onTapGesture { click() }
        .accessibilityElement()
        .accessibilityLabel("Touchpad")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { click() }

      Capsule()
        .fill(.fill.tertiary)
        .frame(width: 44)
        .overlay {
          VStack {
            Image(systemName: "chevron.up")
            Spacer()
            Image(systemName: "chevron.down")
          }
          .foregroundStyle(.secondary)
          .padding(.vertical, 18)
        }
        .contentShape(.capsule)
        .highPriorityGesture(
          DragGesture(minimumDistance: 2)
            .onChanged { drag in
              link?.scroll((drag.translation.height - lastScroll) / 6)
              lastScroll = drag.translation.height
            }
            .onEnded { _ in lastScroll = 0 }
        )
        .accessibilityElement()
        .accessibilityLabel("Scroll")
        .accessibilityAdjustableAction { link?.scroll($0 == .increment ? -3 : 3) }
    }
  }

  private func click() {
    tapped()
    link?.click()
  }
}

/// Types into the text field in focus on the TV.
private struct KeyboardSheet: View {
  @Environment(TVStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var text = ""
  @FocusState private var isFocused: Bool

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Text to type on the TV", text: $text, axis: .vertical)
            .focused($isFocused)
            .textInputAutocapitalization(.never)
          Button("Type on TV", systemImage: "keyboard") { type() }
            .disabled(text.isEmpty)
        } footer: {
          Text("First select a text field on the TV.")
        }
        Section {
          Button("Delete a Character", systemImage: "delete.left") { store.run("keyboardKey", "backspace") }
          Button("Enter", systemImage: "return") { store.run("keyboardKey", "enter") }
        }
      }
      .navigationTitle("Keyboard")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
      }
      .onAppear { isFocused = true }
    }
    .presentationDetents([.medium, .large])
  }

  private func type() {
    let typed = String(text.prefix(500))
    Task {
      if await store.send("sendText", .string(typed)) { text = "" }
      else { dismiss() }
    }
  }
}

private struct MoreKeysSheet: View {
  @Environment(TVStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityDifferentiateWithoutColor) private var needsNames
  @State private var presses = 0

  private let colours: [(LocalizedStringKey, String, Color)] = [
    ("Red", "red", .red), ("Green", "green", .green), ("Yellow", "yellow", .yellow), ("Blue", "blue", .blue),
  ]

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 14) {
          LazyVGrid(columns: Array(repeating: GridItem(spacing: 14), count: 3), spacing: 14) {
            ForEach(1..<10) { number("\($0)") }
            RemoteKey("Guide", systemImage: "list.bullet.rectangle") { press("guide") }
            number("0")
            RemoteKey("Info", systemImage: "info.circle") { press("info") }
          }
          HStack(spacing: 14) {
            ForEach(colours, id: \.1) { name, key, colour in
              Button { press(key) } label: {
                VStack(spacing: 4) {
                  Capsule().fill(colour.gradient).frame(height: 28)
                  if needsNames { Text(name).font(.footnote) }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
              }
              .buttonStyle(PressedStyle())
              .accessibilityLabel(name)
            }
          }
        }
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity)
        .padding(20)
      }
      .navigationTitle("More Keys")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
      }
      .sensoryFeedback(.impact(weight: .light), trigger: presses)
    }
    .presentationDetents([.medium, .large])
  }

  private func press(_ key: String) {
    presses += 1
    store.key(key)
  }

  private func number(_ digit: String) -> some View {
    Button { press(digit) } label: {
      Text(verbatim: digit).font(.title2.weight(.medium)).monospacedDigit()
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(.fill.tertiary, in: .rect(cornerRadius: Metrics.corner))
        .contentShape(.rect)
    }
    .buttonStyle(PressedStyle())
  }
}
