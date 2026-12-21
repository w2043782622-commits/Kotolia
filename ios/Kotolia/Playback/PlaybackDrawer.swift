import SwiftUI
import AVFoundation

/// Keep temporary playback choices with the media session across layout changes.
struct PlaybackOptions {
  var mode = UserDefaults.standard.string(forKey: "subtitleMode") ?? "bilingual"
  var lastMode = "bilingual"
  var fontSize: Double = {
    let saved = UserDefaults.standard.double(forKey: "font")
    return saved.isFinite && saved > 0 ? saved : 18
  }()
  var speed = 1.0
  var muted = false
  var fit = 0
  var zoom = 1.0
  var zoomBeforePinch: Double?
  var pan = CGSize.zero
  mutating func setZoom(_ value: Double) {
    zoomBeforePinch = nil
    zoom = value
    pan = .zero
  }
  var drawer = false
  var adjustingBox = false
}

struct PlaybackDrawer: View {
  @Binding var options: PlaybackOptions
  let media: Record
  let fullscreen: Bool
  let live: Bool
  let player: AVPlayer
  let openStudio: () -> Void
  @EnvironmentObject private var store: LibraryStore
  @AppStorage("holdSpeed") private var holdSpeed = 3.0
  var body: some View {
    PlaybackSettingsPanel(presented: options.drawer, close: { options.drawer = false }) {
      if fullscreen { PlaybackActions(media: media, live: live) }
    } content: {
      if fullscreen && media.isEpisode { Section { PlaybackEpisodes(media: media) } }
      PlaybackPreferences(speed: $options.speed, hold: $holdSpeed, fit: $options.fit,
                          zoom: Binding(get: { options.zoom }, set: { options.setZoom($0) }))
      Section {
        if fullscreen && store.timeline.rows.isEmpty && store.pictureCues.isEmpty {
          Button {
            options.drawer = false
            openStudio()
          } label: { Label("Subtitle options", systemImage: "captions.bubble") }
        }
        subtitleSettings
      }
      if !live && store.media.contains(where: { $0.identifier == media.identifier }) {
        Section {
          Button {
            store.captureCover(media.identifier, player: player)
            options.drawer = false
          } label: { Label("Use current frame as cover", systemImage: "photo") }
        }
      }
    }
  }

  @ViewBuilder private var subtitleSettings: some View {
    LabeledContent("Subtitle display") {
      SubtitleModePicker(mode: $options.mode).labelsHidden()
        .accessibilityIdentifier("player.subtitleMode")
    }.frame(minHeight: 44)
    Stepper(String(format: AppLanguage.text("Text size · %@"), String(Int(options.fontSize))),
            value: $options.fontSize, in: 14...30, step: 2)
      .frame(minHeight: 44).accessibilityIdentifier("player.fontSize")
    Button {
      options.drawer = false
      if options.mode == "hidden" { options.mode = options.lastMode }
      options.adjustingBox = true
    } label: {
      Label("Adjust subtitle box", systemImage: "rectangle.dashed")
    }.accessibilityIdentifier("player.adjustBox")
  }
}

struct PlaybackSettingsPanel<Actions: View, Content: View>: View {
  let presented: Bool
  let close: () -> Void
  @ViewBuilder let actions: () -> Actions
  @ViewBuilder let content: () -> Content
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @GestureState private var drag: CGFloat = 0

  var body: some View {
    GeometryReader { frame in
      let wide = frame.size.width > frame.size.height
      let edge: Edge = wide ? .trailing : .bottom
      ZStack(alignment: wide ? .trailing : .bottom) {
        if presented {
          Color.black.opacity(0.32).ignoresSafeArea().onTapGesture(perform: close)
            .transition(.opacity)
          VStack(spacing: 0) {
            VStack(spacing: 0) {
              if !wide {
                Capsule().fill(.secondary.opacity(0.4)).frame(width: 36, height: 5).padding(.top, 9)
              }
              HStack(spacing: 4) {
                Text("Playback settings").font(.headline)
                Spacer(minLength: 4)
                actions()
                Button(action: close) {
                  Image(systemName: "xmark").font(.body.weight(.semibold))
                    .frame(width: 36, height: 36).background(.quaternary, in: Circle())
                    .frame(width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("Close").accessibilityIdentifier("player.closeDrawer")
                  .keyboardShortcut(.cancelAction)
              }.padding(.leading, 20).padding(.trailing, 10).frame(minHeight: 50)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 8).updating($drag) { value, state, _ in
              state = max(0, wide ? value.translation.width : value.translation.height)
            }.onEnded {
              if (wide ? $0.predictedEndTranslation.width : $0.predictedEndTranslation.height) > 100 { close() }
            })
            Form { content() }
              .scrollContentBackground(.hidden)
              .environment(\.defaultMinListRowHeight, 46)
              .contentMarginsIfAvailable()
          }
          .frame(width: wide ? min(360, frame.size.width * 0.85) : min(540, frame.size.width - 16),
                 height: wide ? max(0, frame.size.height - 16) : min(535, frame.size.height * 0.84))
          .drawerBackground(opaque: opaque)
          .accessibilityAddTraits(.isModal).accessibilityAction(.escape, close)
          .padding(wide ? .trailing : .bottom, 8)
          .offset(x: wide ? drag : 0, y: wide ? 0 : drag)
          .transition(reduceMotion ? .opacity : .move(edge: edge))
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: wide ? .trailing : .bottom)
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: presented)
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: wide)
    }.allowsHitTesting(presented)
  }
}

struct PlaybackPreferences: View {
  @Binding var speed: Double
  @Binding var hold: Double
  @Binding var fit: Int
  @Binding var zoom: Double

  private func row(_ title: LocalizedStringKey, _ symbol: String, _ value: Double) -> some View {
    HStack {
      Label(title, systemImage: symbol).foregroundStyle(Color.primary, Color.accentColor)
      Spacer()
      Text(value.formatted() + "×").monospacedDigit().foregroundStyle(Color.secondary)
      Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Color.secondary)
    }.contentShape(Rectangle())
  }

  var body: some View {
    Section {
      SpeedMenu(rate: speed, select: { speed = $0 }) {
        row("Playback speed", "speedometer", speed)
      }.accessibilityIdentifier("player.speed")
      SpeedMenu(rate: PlaybackSpeed.hold(hold), hold: true, select: { hold = $0 }) {
        row("Long-press speed", "hand.tap", PlaybackSpeed.hold(hold))
      }.accessibilityIdentifier("player.holdSpeed")
    }
    Section {
      Picker(selection: $fit) {
        Text("Fit").tag(0)
        Text("Fill").tag(1)
        Text("Stretch").tag(2)
        Text(verbatim: "16:9").tag(3)
        Text(verbatim: "4:3").tag(4)
      } label: { Label("Aspect ratio", systemImage: "aspectratio") }
        .pickerStyle(.menu).accessibilityIdentifier("player.ratio")
      VStack(spacing: 4) {
        HStack {
          Label("Zoom", systemImage: "plus.magnifyingglass")
          Spacer()
          Text(zoom.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit().foregroundStyle(.secondary)
          Button { zoom = 1 } label: {
            Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44)
          }.buttonStyle(.borderless).accessibilityLabel("Reset zoom").accessibilityIdentifier("player.resetZoom")
            .disabled(zoom == 1)
        }
        Slider(value: $zoom, in: 0.5...2.5, step: 0.05)
          .accessibilityLabel("Zoom").accessibilityIdentifier("player.zoom")
      }
    }
  }
}

private extension View {
  @ViewBuilder func contentMarginsIfAvailable() -> some View {
    if #available(iOS 17, *) { contentMargins(.top, 6, for: .scrollContent) }
    else { self }
  }

  @ViewBuilder func drawerBackground(opaque: Bool) -> some View {
    let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    if opaque {
      background(Color(uiColor: .secondarySystemBackground), in: shape)
    } else if #available(iOS 26, *) {
      glassEffect(.regular, in: shape)
    } else {
      background(.thickMaterial, in: shape)
    }
  }
}
