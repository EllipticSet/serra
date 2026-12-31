import AppIntents
import SwiftUI
import WidgetKit

@main
struct SerraWidgets: WidgetBundle {
  var body: some Widget { RemoteWidget() }
}

/// A small remote for the TV in use. Its only state is the mute and whether
/// there is a TV, and the app reloads it when that changes.
struct RemoteWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "Remote", provider: Provider()) { entry in
      Group {
        if entry.state == .noTV { NoTVView() } else { RemoteWidgetView(isMuted: entry.state == .muted) }
      }
      .containerBackground(.background, for: .widget)
    }
    .configurationDisplayName("Remote")
    .description("Control the TV you’re using in Serra.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

private struct Entry: TimelineEntry {
  let date: Date
  var state = WidgetState.ready
}

private struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Entry { Entry(date: .now) }
  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now, state: context.isPreview ? .ready : .current)) }
  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    var entries = [Entry(date: .now, state: .current)]
    // Nobody tells the widget when the TV's own remote ends the mute, so it
    // doesn't claim one for long.
    if entries[0].state == .muted { entries.append(Entry(date: .now + 3600)) }
    completion(Timeline(entries: entries, policy: .never))
  }
}

/// Tapping it opens the app, as anywhere on a widget without a button.
private struct NoTVView: View {
  var body: some View {
    VStack(spacing: 6) {
      Image(systemName: "av.remote.fill").font(.largeTitle).foregroundStyle(Color("AccentColor")).widgetAccentable()
        .accessibilityHidden(true)
      Text("Add Your TV").font(.headline)
      Text("Open Serra to get started.").font(.caption).foregroundStyle(.secondary)
    }
    .multilineTextAlignment(.center)
    .minimumScaleFactor(0.7)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityElement(children: .combine)
  }
}

private struct RemoteWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let isMuted: Bool

  var body: some View {
    if family == .systemSmall {
      Grid(horizontalSpacing: 8, verticalSpacing: 8) {
        GridRow { power; mute }
        GridRow { volumeDown; volumeUp }
      }
    } else {
      HStack(spacing: 14) {
        DirectionPad()
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
          GridRow { power; back; home }
          GridRow { mute; volumeDown; volumeUp }
        }
      }
    }
  }

  private var power: some View { Key("Power", systemImage: "power", key: .power, colour: .red) }
  private var mute: some View { Key(isMuted ? "Unmute" : "Mute", systemImage: "speaker.slash.fill", key: .mute, isOn: isMuted) }
  private var volumeDown: some View { Key("Volume Down", systemImage: "minus", key: .volumeDown) }
  private var volumeUp: some View { Key("Volume Up", systemImage: "plus", key: .volumeUp) }
  private var back: some View { Key("Back", systemImage: "arrow.uturn.backward", key: .back) }
  private var home: some View { Key("Home", systemImage: "house.fill", key: .home) }
}

private struct Key: View {
  let title: LocalizedStringKey
  let systemImage: String
  let key: WidgetKey
  let isOn: Bool
  let colour: Color
  @Environment(\.widgetRenderingMode) private var renderingMode

  init(_ title: LocalizedStringKey, systemImage: String, key: WidgetKey, isOn: Bool = false, colour: Color = .primary) {
    self.colour = colour
    self.isOn = isOn
    self.title = title
    self.systemImage = systemImage
    self.key = key
  }

  var body: some View {
    Button(intent: PressKeyIntent(key)) {
      Image(systemName: systemImage)
        .font(.title3.weight(.semibold))
        .widgetAccentable()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(isFilled ? AnyShapeStyle(.background) : AnyShapeStyle(colour))
        .background(fill, in: .rect(cornerRadius: 16))
        .contentShape(.rect(cornerRadius: 16))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
  }

  /// A tinted Home Screen gives every colour the same tint, which would hide
  /// the symbol on a solid key.
  private var isFilled: Bool { isOn && renderingMode == .fullColor }

  private var fill: AnyShapeStyle {
    if isFilled { AnyShapeStyle(Color("AccentColor")) }
    else if isOn { AnyShapeStyle(.fill) }
    else { AnyShapeStyle(.fill.tertiary) }
  }
}

private struct DirectionPad: View {
  var body: some View {
    Grid(horizontalSpacing: 0, verticalSpacing: 0) {
      GridRow {
        gap
        arrow("Up", "chevron.up", .up)
        gap
      }
      GridRow {
        arrow("Left", "chevron.left", .left)
        Button(intent: PressKeyIntent(.ok)) {
          Text(verbatim: "OK").font(.headline).minimumScaleFactor(0.6).lineLimit(1)
            .widgetAccentable()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.fill.secondary, in: .circle)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        arrow("Right", "chevron.right", .right)
      }
      GridRow {
        gap
        arrow("Down", "chevron.down", .down)
        gap
      }
    }
    .background(.fill.tertiary, in: .circle)
    .aspectRatio(1, contentMode: .fit)
    // The directions are the TV's, whichever way the language reads.
    .environment(\.layoutDirection, .leftToRight)
  }

  private var gap: some View { Color.clear.accessibilityHidden(true) }

  private func arrow(_ title: LocalizedStringKey, _ symbol: String, _ key: WidgetKey) -> some View {
    Button(intent: PressKeyIntent(key)) {
      Image(systemName: symbol).font(.headline)
        .widgetAccentable()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
  }
}

#Preview("Small", as: .systemSmall) { RemoteWidget() } timeline: { Entry(date: .now) }
#Preview("Medium", as: .systemMedium) { RemoteWidget() } timeline: {
  Entry(date: .now)
  Entry(date: .now, state: .muted)
  Entry(date: .now, state: .noTV)
}
