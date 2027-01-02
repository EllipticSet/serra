import SwiftUI

struct RemoteView: View {
  @Environment(TVStore.self) private var store
  @AppStorage("remoteUsesTouchpad") private var usesTouchpad = false
  @State private var isAdding = false
  @State private var isTyping = false
  @State private var showsMoreKeys = false
  @State private var presses = 0
  @State private var isSettingVolume = false
  @State private var isChoosingChannel = false
  /// What is typed in either alert.
  @State private var number = ""

  var body: some View {
    NavigationStack {
      WhenConnected {
        Halves {
          remote(withContext: false)
        } context: {
          onTheTV
        } single: {
          remote(withContext: true)
        }
        .disabled(!store.canControl)
      }
      .navigationTitle(store.selected?.name ?? "")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) { TVMenu(isAdding: $isAdding) }
        // The last to go where the bar runs out of room.
        if #available(iOS 27.0, *) {
          ToolbarItem(placement: .topBarTrailing) { powerButton }.visibilityPriority(.high)
        } else {
          ToolbarItem(placement: .topBarTrailing) { powerButton }
        }
      }
      .sheet(isPresented: $isAdding) { AddTVView() }
      .sheet(isPresented: $isTyping) { KeyboardSheet() }
      .sheet(isPresented: $showsMoreKeys) { MoreKeysSheet() }
      .alert("Volume", isPresented: $isSettingVolume) {
        TextField(store.volume.map { "\(Int($0))" } ?? "", text: $number).keyboardType(.numberPad)
        Button("Cancel", role: .cancel) {}
        Button("Set") { setVolume() }.disabled(typedVolume == nil)
      } message: {
        Text("From 0 to 100.")
      }
      .alert("Channel Number", isPresented: $isChoosingChannel) {
        TextField("Number", text: $number).keyboardType(.numberPad)
        Button("Cancel", role: .cancel) {}
        Button("Go") { goToChannel() }.disabled(typedChannel == nil)
      } message: {
        Text("Typed on the TV, as with the number keys of its remote.")
      }
      .sensoryFeedback(.impact(weight: .medium), trigger: presses)
    }
  }

  /// The remote as large as fits, so that it scrolls only as a last resort.
  /// With the context, what is on the TV goes above it.
  private func remote(withContext: Bool) -> some View {
    GeometryReader { space in
      let isWide = space.size.width > space.size.height
      ViewThatFits(in: .vertical) {
        if !withContext { layout(.large, isWide: isWide, withContext: false) }
        layout(.regular, isWide: isWide, withContext: withContext)
        layout(.small, isWide: isWide, withContext: withContext)
        ScrollView { layout(.small, isWide: isWide, withContext: withContext) }
          .scrollBounceBehavior(.basedOnSize)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: withContext ? .top : .center)
    }
  }

  private func layout(_ size: RemoteSize, isWide: Bool, withContext: Bool) -> some View {
    VStack(spacing: size.spacing) {
      if showsTouchpad {
        touchpad(size, isWide: isWide, withContext: withContext)
      } else if isWide {
        if withContext { summary }
        HStack(spacing: 32) {
          VStack(spacing: size.spacing) { directions(size) }.frame(maxWidth: 260)
          keys(size)
        }
      } else {
        if withContext { summary }
        directions(size)
        keys(size)
      }
    }
    .frame(maxWidth: isWide || showsTouchpad ? 860 : 460)
    .frame(maxWidth: .infinity)
    .padding(.horizontal, 20)
    // The touchpad would otherwise touch what is above it on iPhone Duo.
    .padding(.top, showsTouchpad && !withContext ? 16 : 0)
    .padding(.bottom, 8)
    .environment(\.remoteSize, size)
  }

  /// What the TV shows and its inputs, on the remote itself.
  @ViewBuilder private var summary: some View {
    UpdateNotice()
    nowShowing()
    if store.isAwake { inputs }
  }

  /// What the TV shows and what else it could, beside the remote.
  private var onTheTV: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        UpdateNotice()
        nowShowing(.leading)
        if store.isAwake {
          TileSection("Inputs", store.inputs) { input in AppTile(item: input) { open(input) } }
          AppsSection(apps: store.rowApps, folder: store.folderApps, open: open)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(20)
    }
    .scrollBounceBehavior(.basedOnSize)
  }

  private func keys(_ size: RemoteSize) -> some View {
    VStack(spacing: size.spacing) {
      navigation
      rockers(size)
      playback
    }
  }

  private func open(_ item: TVStore.AppItem) {
    presses += 1
    store.open(item)
  }

  private func press(_ key: String) {
    presses += 1
    store.key(key)
  }

  private var typedVolume: Int? { Int(number).flatMap { (0...100).contains($0) ? $0 : nil } }

  private func setVolume() {
    guard let volume = typedVolume else { return }
    presses += 1
    store.run("volume", .number(Double(volume)), hold: "volume")
  }

  private var typedChannel: String? {
    (1...4).contains(number.count) && number.allSatisfy { ("0"..."9").contains($0) } ? number : nil
  }

  private func goToChannel() {
    guard let channel = typedChannel else { return }
    presses += 1
    store.type(channel: channel)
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

  private func nowShowing(_ alignment: HorizontalAlignment = .center) -> some View {
    VStack(alignment: alignment, spacing: 2) {
      Text("On Screen").font(.footnote).foregroundStyle(.secondary)
      Text(store.nowShowing).font(.title3.weight(.semibold))
        .multilineTextAlignment(alignment == .leading ? .leading : .center)
      if store.isScreenOff {
        Button("Turn Screen On") {
          presses += 1
          store.run("screenOn")
        }.buttonStyle(.bordered).padding(.top, 6)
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
            open(input)
          } label: {
            HStack(spacing: 8) {
              if input.picture != nil {
                TVImage(address: input.picture, corner: 4, iconStyle: isOn ? AnyShapeStyle(.background) : AnyShapeStyle(.tint)) { Color.clear }
                  .frame(width: 22, height: 22)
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

  private var hasPointer: Bool { store.caps["pointer"].isTrue }
  private var showsTouchpad: Bool { hasPointer && usesTouchpad }

  private var controlPicker: some View {
    Picker("Control", selection: $usesTouchpad) {
      Text("Buttons").tag(false)
      Text("Touchpad").tag(true)
    }
    .pickerStyle(.segmented)
    .frame(maxWidth: 260)
    .sensoryFeedback(.selection, trigger: usesTouchpad)
  }

  @ViewBuilder private func directions(_ size: RemoteSize) -> some View {
    if hasPointer { controlPicker }
    DirectionPad(press: press)
      .frame(width: size.pad, height: size.pad)
  }

  /// The touchpad in all the room that is left, with only the keys that go
  /// with a pointer. They go beside it where the screen is wider than tall.
  private func touchpad(_ size: RemoteSize, isWide: Bool, withContext: Bool) -> some View {
    let arrangement = isWide ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: size.spacing))
    return arrangement {
      VStack(spacing: size.spacing) {
        if withContext { summary }
        controlPicker
        navigation
      }
      .frame(maxWidth: isWide ? 320 : .infinity)
      Touchpad(link: store.pointer) { presses += 1 }
        .frame(minHeight: size.pad, idealHeight: size.pad, maxHeight: .infinity)
    }
  }

  private var navigation: some View {
    HStack(spacing: 14) {
      RemoteKey("Back", systemImage: "arrow.uturn.backward") { press("back") }
      RemoteKey("Home", systemImage: "house.fill") { press("home") }
      RemoteKey("Settings", systemImage: "gearshape.fill") { press("settings") }
      RemoteKey("Keyboard", systemImage: "keyboard") {
        presses += 1
        isTyping = true
      }
    }
  }

  private func rockers(_ size: RemoteSize) -> some View {
    HStack(spacing: 14) {
      Rocker(up: ("Volume Up", "plus"), down: ("Volume Down", "minus")) { step in
        presses += 1
        store.run("volumeStep", .number(Double(step)), quiet: true)
      } middle: {
        // Some sound outputs only go up and down.
        if let volume = store.volume {
          RockerValue("\(Int(volume))") {
            presses += 1
            number = ""
            isSettingVolume = true
          }
          .accessibilityLabel("Volume")
          .accessibilityValue("\(Int(volume))")
          .accessibilityHint("Sets an exact volume")
        } else {
          Text("Vol").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
        }
      }
      VStack(spacing: size.spacing) {
        RemoteKey(store.isMuted ? "Unmute" : "Mute", systemImage: store.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                  isOn: store.isMuted) {
          presses += 1
          store.run("mute", .bool(!store.isMuted), hold: "muted")
        }
        RemoteKey("More Keys", systemImage: "circle.grid.3x3.fill") {
          presses += 1
          showsMoreKeys = true
        }
      }
      Rocker(up: ("Channel Up", "chevron.up"), down: ("Channel Down", "chevron.down")) { step in
        presses += 1
        store.run("channel", step > 0 ? "up" : "down", quiet: true)
      } middle: {
        RockerValue(String(localized: "Ch")) {
          presses += 1
          number = ""
          isChoosingChannel = true
        }
        .accessibilityLabel("Channel Number")
        .accessibilityHint("Goes to a channel by its number")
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

/// How large the remote is drawn, for the room there is.
enum RemoteSize {
  case small, regular, large

  var key: CGFloat { switch self { case .small: 46; case .regular: 52; case .large: 58 } }
  var pad: CGFloat { switch self { case .small: 176; case .regular: 214; case .large: 244 } }
  var spacing: CGFloat { switch self { case .small: 10; case .regular: 14; case .large: 16 } }
}

extension EnvironmentValues {
  @Entry var remoteSize = RemoteSize.regular
}

/// One of the remote's keys.
struct RemoteKey: View {
  @Environment(\.remoteSize) private var size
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
        .frame(maxWidth: .infinity, minHeight: size.key)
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

private struct Rocker<Middle: View>: View {
  @Environment(\.remoteSize) private var size
  let up: (LocalizedStringKey, String)
  let down: (LocalizedStringKey, String)
  let step: (Int) -> Void
  @ViewBuilder let middle: Middle

  var body: some View {
    VStack(spacing: 0) {
      half(up, 1)
      middle
      half(down, -1)
    }
    // As tall as the two keys beside it, however large the text.
    .frame(maxWidth: .infinity, minHeight: size.key * 2 + size.spacing, maxHeight: .infinity)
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

/// What a rocker changes, to tap and type instead.
private struct RockerValue: View {
  let title: String
  let action: () -> Void

  init(_ title: String, action: @escaping () -> Void) {
    self.title = title
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Text(title).font(.subheadline.weight(.semibold)).monospacedDigit()
        .padding(.horizontal, 12).padding(.vertical, 3)
        .frame(minWidth: 52)
        .background(.fill.tertiary, in: .capsule)
        // Easier to hit than the capsule alone.
        .frame(maxWidth: .infinity, minHeight: 36)
        .contentShape(.rect)
    }
    .buttonStyle(PressedStyle())
  }
}

private struct DirectionPad: View {
  @Environment(\.remoteSize) private var size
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
          .frame(width: size.pad * 0.4, height: size.pad * 0.4)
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
        .frame(width: size.pad * 0.3, height: size.pad * 0.3)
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
  @State private var presses = 0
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
          Button("Delete a Character", systemImage: "delete.left") { press("backspace") }
          Button("Enter", systemImage: "return") { press("enter") }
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
      .sensoryFeedback(.impact(weight: .medium), trigger: presses)
    }
    .presentationDetents([.medium, .large])
  }

  private func press(_ key: String) {
    presses += 1
    store.run("keyboardKey", .string(key))
  }

  private func type() {
    presses += 1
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
      .sensoryFeedback(.impact(weight: .medium), trigger: presses)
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
