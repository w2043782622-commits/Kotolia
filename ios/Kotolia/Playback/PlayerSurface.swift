import AVKit
import SwiftUI

final class PictureView: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }
  var video: AVPlayerLayer { layer as! AVPlayerLayer }
  var readiness: NSKeyValueObservation?
}

struct Picture: UIViewRepresentable {
  let player: AVPlayer
  let gravity: AVLayerVideoGravity

  var onReady: (() -> Void)?
  func makeUIView(context: Context) -> PictureView {
    let view = PictureView()
    if let onReady {
      view.readiness = view.video.observe(\.isReadyForDisplay, options: [.new]) { _, change in
        if change.newValue == true { DispatchQueue.main.async { onReady() } }
      }
    }
    return view
  }
  func updateUIView(_ view: PictureView, context: Context) {
    if view.video.player !== player { view.video.player = player }
    view.video.videoGravity = gravity
  }
}

extension View {
  @ViewBuilder func playbackGlass(interactive: Bool = false) -> some View {
    if #available(iOS 26, *) {
      glassEffect(interactive ? .clear.interactive() : .clear, in: Capsule())
    } else {
      background(.ultraThinMaterial, in: Capsule()).environment(\.colorScheme, .dark)
    }
  }

  @ViewBuilder func groupedGlass() -> some View {
    if #available(iOS 26, *) {
      GlassEffectContainer(spacing: 4) { self }
    } else {
      self
    }
  }
}

/// What a full screen picture takes beyond the safe area. It stays in the middle of the screen and gives up
/// only what both sides give up, so a bar along one edge never pushes it aside.
struct PictureBleed: Shape {
  var edges = EdgeInsets()
  /// With nothing over the screen, the controls reach across the room kept for a hidden clock as well.
  var reach = EdgeInsets()

  init() {}
  init(_ safe: EdgeInsets, clear: Bool) {
    if clear { reach = EdgeInsets(top: 0, leading: -safe.leading, bottom: 0, trailing: -safe.trailing) }
    let side = min(safe.leading, safe.trailing), end = min(safe.top, safe.bottom)
    edges = EdgeInsets(top: safe.top - end, leading: safe.leading - side, bottom: safe.bottom - end, trailing: safe.trailing - side)
  }

  var padding: EdgeInsets { EdgeInsets(top: -edges.top, leading: -edges.leading, bottom: -edges.bottom, trailing: -edges.trailing) }
  /// From the middle of the safe area to the middle of the picture.
  var shift: CGFloat { (edges.trailing - edges.leading + reach.trailing - reach.leading) / 2 }

  func path(in rect: CGRect) -> Path {
    Path(CGRect(x: rect.minX - edges.leading, y: rect.minY - edges.top,
                width: rect.width + edges.leading + edges.trailing, height: rect.height + edges.top + edges.bottom))
  }
}

struct PlayerSurface: View {
  @ObservedObject var fast: HLSFastPlayback
  private var player: AVPlayer { fast.player }
  let time: Int
  let duration: Int
  let captions: [CaptionLine]
  let seekable: Bool
  let divided: Bool
  let bleed: PictureBleed
  @Binding var options: PlaybackOptions
  @Binding var fullscreen: Bool
  @ObservedObject var orientation: PlaybackOrientation
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  let seek: (Int) -> Void
  let hasSubtitles: Bool
  let back: () -> Void
  let requestCaptions: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @State private var controls = true
  @State private var firstFrame = false
  @State private var playing = false
  @State private var waiting = false
  @State private var stalled = false
  @AppStorage("swipeToSeek") private var swipe = true
  @State private var preview: SeekPreview?
  @AppStorage("holdSpeed") private var storedHoldSpeed = 3.0
  private var holdSpeed: Double {
    PlaybackSpeed.hold(storedHoldSpeed)
  }
  @State private var held = false
  @State private var volume: Float = 1
  @State private var adjustment: String?
  @State private var pinching = false
  private var accelerating: Bool { held && playing }
  @State private var drag: Double?
  @State private var revision = 0
  private var fit: Int { options.fit }
  private var speed: Double { options.speed }
  private var muted: Bool { options.muted }
  private var mode: String { options.mode }
  private var length: Int { seekable ? duration : 0 }
  private var visible: Bool { controls && !pinching && !accelerating && preview == nil && !options.adjustingBox && !options.drawer }
  private var autoHide: Bool { !voiceOver && visible && playing && drag == nil }
  private var gravity: AVLayerVideoGravity {
    fit == 0 ? .resizeAspect : fit == 1 ? .resizeAspectFill : .resize
  }

  func jump(_ offset: Int) {
    guard length > 0 else { return }
    seek(min(duration, max(0, time + offset)))
    revision += 1
  }
  func togglePlay() {
    if playing { fast.pause() }
    else {
      if duration > 0 && time >= duration - 100 { seek(0) }
      fast.play(speed, store: store)
    }
    revision += 1
  }
  func icon(_ label: String, _ name: String, size: CGFloat = 18, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: name).font(.system(size: size, weight: .medium)).frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }.accessibilityLabel(label)
  }
  private func tools(inline: Bool, width: CGFloat) -> some View {
    HStack(spacing: 4) {
      HStack(spacing: 0) {
        icon(muted ? AppLanguage.text("Unmute") : AppLanguage.text("Mute"), muted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
          options.muted.toggle()
          player.isMuted = muted
          fast.queue?.isMuted = muted
          revision += 1
        }
        let enabled = hasSubtitles && mode != "hidden"
        let label = enabled ? AppLanguage.text("Hide subtitles") : AppLanguage.text("Show subtitles")
        icon(hasSubtitles ? label : AppLanguage.text("Create subtitles"),
             enabled ? "captions.bubble.fill" : "captions.bubble") {
          if hasSubtitles { options.mode = enabled ? "hidden" : options.lastMode }
          else { requestCaptions() }
          revision += 1
        }.accessibilityIdentifier("player.captions")
      }.padding(.horizontal, 4).playbackGlass()
      Spacer(minLength: 0)
      if inline {
        let showSkip = length > 0 && width >= (fullscreen ? 454 : 366)
        HStack(spacing: 0) {
          if showSkip {
            icon(AppLanguage.text("Back 10 seconds"), "gobackward.10") { jump(-10000) }
          }
          playButton(diameter: 44)
          if showSkip {
            icon(AppLanguage.text("Forward 10 seconds"), "goforward.10") { jump(10000) }
          }
        }.playbackGlass()
        Spacer(minLength: 0)
      }
      HStack(spacing: 0) {
        if fullscreen {
          icon(AppLanguage.text("Rotate screen"), "rotate.right") {
            orientation.rotate {
              store.note = AppLanguage.text("Rotation is managed by the system in this window.")
            }
            revision += 1
          }
          .accessibilityIdentifier("player.orientation")
          .accessibilityValue(orientation.direction.title)
          .disabled(orientation.locked)
          icon(orientation.locked ? AppLanguage.text("Unlock rotation") : AppLanguage.text("Lock rotation"),
               orientation.locked ? "lock.rotation" : "lock.open") {
            if !orientation.toggleLock() { store.note = AppLanguage.text("Rotation is managed by the system in this window.") }
            revision += 1
          }.accessibilityIdentifier("player.lockRotation")
        }
        let exit = fullscreen && !hasSubtitles
        let label = fullscreen ? AppLanguage.text("Exit full screen") : AppLanguage.text("Full screen")
        let symbol = fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
        // Half folded, no single picture could fill the screen.
        if !divided {
          icon(exit ? AppLanguage.text("Back") : label, exit ? "chevron.backward" : symbol) {
            if fullscreen { back() } else { fullscreen = true }
            revision += 1
          }.accessibilityIdentifier("player.fullscreen")
        }
        icon(AppLanguage.text("Playback settings"), "ellipsis") {
          options.drawer = true
          revision += 1
        }.accessibilityIdentifier("player.more")
      }.padding(.horizontal, 5).playbackGlass()
    }.padding(.horizontal, 12)
  }

  private func playButton(diameter: CGFloat) -> some View {
    Button(action: togglePlay) {
      Image(systemName: playing ? "pause.fill" : "play.fill")
        .font(.system(size: diameter < 50 ? 18 : 24, weight: .semibold))
        .frame(width: diameter, height: diameter).contentShape(Circle())
    }
    .accessibilityLabel(playing ? AppLanguage.text("Pause") : AppLanguage.text("Play"))
    .accessibilityIdentifier("player.playPause")
    .accessibilityActions {
      if length > 0 {
        Button("Back 10 seconds") { jump(-10000) }
        Button("Forward 10 seconds") { jump(10000) }
      }
    }
  }

  private var transport: some View {
    HStack(spacing: 20) {
      if length > 0 {
        icon(AppLanguage.text("Back 10 seconds"), "gobackward.10", size: 21) { jump(-10000) }
          .playbackGlass(interactive: true)
      }
      playButton(diameter: 56).playbackGlass(interactive: true)
      if length > 0 {
        icon(AppLanguage.text("Forward 10 seconds"), "goforward.10", size: 21) { jump(10000) }
          .playbackGlass(interactive: true)
      }
    }
  }

  private var coverage: some View {
    let source = store.selected?.s("url")
    let cached = store.saving.flatMap { $0.source.absoluteString == source ? $0.downloaded : nil } ?? []
    let local = store.selected?.s("kind") != "online_stream"
    let buffered = player.currentItem?.loadedTimeRanges.map { $0.timeRangeValue } ?? []
    let captions = store.studio.list("captionRanges")
    // The system slider owns the thumb and played fill above this track.
    return Canvas { context, size in
      func span(_ start: Double, _ end: Double, in path: inout Path) {
        guard start.isFinite, end.isFinite, duration > 0 else { return }
        let scale = size.width / Double(duration)
        let x = max(0, start) * scale, right = min(size.width, end * scale)
        if x < right { path.addRect(CGRect(x: x, y: 0, width: right - x, height: size.height)) }
      }
      var video = Path(), subtitles = Path()
      if local { span(0, Double(duration), in: &video) }
      for range in buffered { span(range.start.seconds * 1000, range.end.seconds * 1000, in: &video) }
      for row in cached { span(Double(row.n("start")), Double(row.n("end")), in: &video) }
      for row in captions { span(Double(row.n("start")), Double(row.n("end")), in: &subtitles) }
      context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.267)))
      context.fill(video, with: .color(Color(white: 0.467)))
      context.fill(subtitles, with: .color(Color(white: 0.667)))
      context.clip(to: video)
      context.fill(subtitles, with: .color(Color(white: 0.867)))
    }.frame(height: 6).clipShape(Capsule()).allowsHitTesting(false)
  }

  private var timeline: some View {
    HStack(spacing: 10) {
      Text(timeLabel(Int(drag ?? Double(time))))
      PlaybackSlider(position: time, duration: duration, drag: $drag) { target in
        seek(target)
        revision += 1
      }.frame(height: 44)
        .background {
          TimelineView(.periodic(from: .now, by: 0.5)) { _ in coverage.padding(.horizontal, 8) }
        }
      Text(timeLabel(duration))
      QuickPlaybackSpeed(rate: speed) {
        let rates = [0.75, 1, 1.25, 1.5, 2, 3]
        options.speed = rates[((rates.firstIndex(of: speed) ?? -1) + 1) % rates.count]
        revision += 1
      }
    }.monospacedDigit().font(.caption.weight(.medium)).lineLimit(1)
      .padding(.horizontal, 16).frame(height: 44)
  }

  private var picture: some View {
    GeometryReader { box in
      let bounds = CGRect(origin: .zero, size: box.size)
      let frame = fit < 3 ? bounds : AVMakeRect(
        aspectRatio: fit == 3 ? CGSize(width: 16, height: 9) : CGSize(width: 4, height: 3),
        insideRect: bounds)
      ZStack {
        Picture(player: player, gravity: gravity, onReady: { firstFrame = true })
        // Fast clips lie over the stream, so neither switch can show an empty layer.
        if let clips = fast.queue ?? fast.staged {
          Picture(player: clips, gravity: gravity, onReady: { fast.pictureReady = true })
            .id(ObjectIdentifier(clips)).opacity(fast.queue == nil ? 0 : 1)
        }
      }
        .frame(width: frame.width, height: frame.height)
        .scaleEffect(options.zoom)
        .offset(fullscreen ? options.pan : .zero)
        .onChange(of: box.size) { _ in options.pan = .zero }
        .onChange(of: fit) { _ in options.pan = .zero }
        .position(x: frame.midX, y: frame.midY)
    }.allowsHitTesting(false)
  }

  private var pictureAspect: CGFloat {
    if fit == 3 { return 16 / 9 }
    if fit == 4 { return 4 / 3 }
    guard fit == 0, let size = player.currentItem?.presentationSize, size.height > 0 else { return 0 }
    return size.width / size.height
  }

  private var gestures: some View {
    PlayerGestures(time: time, duration: length, swipe: swipe, voiceOver: voiceOver,
                   fullscreen: fullscreen, aspect: pictureAspect, pinching: pinching, zoom: options.zoom,
                   offset: $options.pan, preview: $preview, held: $held, volume: $volume, adjustment: $adjustment) {
      controls.toggle()
    } doubleTap: { fraction in
      if fraction < 0.35 { jump(-10000) }
      else if fraction > 0.65 { jump(10000) }
      else { togglePlay() }
      controls = true
    } seek: { target in
      seek(target)
      controls = true
      revision += 1
    }
  }

  private var overlay: some View {
    GeometryReader { frame in
      // A compact phone has room for a single row of buttons above the text.
      let size = frame.size
      let inline = size.height < 280
      VStack(spacing: 0) {
        tools(inline: inline, width: size.width)
        if fullscreen, let download = store.playbackDownload {
          PlaybackResourceStatus(download: download)
            .frame(maxWidth: 360).padding(.horizontal, 12).padding(.vertical, 4)
            .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 8).tint(.white)
        } else if fullscreen && store.captionActive {
          CaptionProgressView(compact: true)
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(.black.opacity(0.72), in: Capsule())
            .padding(.horizontal, 8).allowsHitTesting(false)
        }
        Spacer(minLength: 0)
        if !inline {
          transport.offset(x: bleed.shift)
          Spacer(minLength: 0)
          if !captions.isEmpty && mode != "hidden" {
            Color.clear.frame(maxHeight: 56).allowsHitTesting(false)
          }
        }
        if length > 0 { timeline }
      }
      .padding(.top, 8).padding(.bottom, 4)
      .groupedGlass()
    }
    .transition(.opacity)
  }

  var body: some View {
    ZStack {
      ZStack {
        Color.black
        picture
        if visible { Color.black.opacity(reduceTransparency ? 0.55 : 0.35).allowsHitTesting(false) }
        if !options.adjustingBox { gestures }
        if preview == nil {
          if !store.pictureCues.isEmpty && mode != "hidden" {
            PictureOverlay(rows: store.pictureCues, time: time)
          } else if options.adjustingBox || (!captions.isEmpty && mode != "hidden") {
            SubtitleBox(captions: captions, fontSize: options.fontSize, showControls: visible,
                        adjusting: $options.adjustingBox)
          }
        }
      }.padding(bleed.padding)
      if stalled && !visible && preview == nil {
        ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false)
          .accessibilityIdentifier("player.waiting")
      }
      if let adjustment {
        LevelFeedback(text: adjustment)
          .frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
      } else if let preview {
        SeekCard(preview: preview, item: player.currentItem)
          .id(player.currentItem)
          .allowsHitTesting(false).accessibilityIdentifier("player.seekPreview")
      } else if accelerating {
        Text(holdSpeed.formatted() + "×  " + (holdSpeed > 1 ? AppLanguage.text("Fast-forwarding") : AppLanguage.text("Playing")))
          .font(.subheadline.bold())
          .padding(.horizontal, 14).padding(.vertical, 7)
          .background(.black.opacity(0.68), in: Capsule()).padding(.top, 12)
          .frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
      } else if visible {
        overlay.padding(bleed.reach)
      }
    }
    .background {
      if fullscreen && !options.drawer && !options.adjustingBox && !voiceOver {
        PicturePinch { delta in
          pinching = delta != nil
          guard let delta else { return }
          held = false
          preview = nil
          let old = options.zoom
          if options.zoomBeforePinch == nil { options.zoomBeforePinch = old }
          let value = min(2.5, max(min(1, old), old * delta.scale))
          options.zoom = value
          options.pan = PictureTransform.offset(options.pan, focus: delta.focus, motion: delta.motion,
            factor: value / old, zoom: value, viewport: delta.size, aspect: pictureAspect)
        }.padding(bleed.padding)
      }
    }
    .overlay(alignment: .top) {
      if fullscreen && !options.drawer {
        ZoomFeedback(percent: Int((options.zoom * 100).rounded()), pinching: pinching)
      }
    }
    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: visible)
    .clipShape(bleed).foregroundStyle(.white).buttonStyle(.plain)
    .background {
      if store.openingCover != nil {
        GeometryReader { geometry in
          Color.clear.preference(key: PictureDestination.self, value: PictureDestination(
            frame: geometry.frame(in: .global), ready: firstFrame, fullscreen: fullscreen))
        }.padding(bleed.padding)
      }
    }
    .onReceive(player.publisher(for: \.timeControlStatus)) { status in
      playing = status != .paused || fast.queue != nil
      waiting = status == .waitingToPlayAtSpecifiedRate
      if !playing { controls = true }
    }
    .task(id: waiting && fast.queue == nil) {
      stalled = false
      guard waiting, fast.queue == nil else { return }
      // Short waits, such as a jump, pass without a sign.
      try? await Task.sleep(for: .milliseconds(800))
      if !Task.isCancelled { stalled = true }
    }
    .onChange(of: fast.queue != nil) { active in
      playing = active || player.timeControlStatus != .paused
      if !playing { controls = true }
    }
    .onChange(of: accelerating) { active in
      guard playing else { return }
      fast.play(active ? holdSpeed : speed, store: store)
    }
    .onChange(of: volume) { value in
      player.volume = value
      fast.queue?.volume = value
    }
    .onChange(of: speed) { speed in
      player.defaultRate = Float(speed)
      if playing && !accelerating { fast.play(speed, store: store) }
      revision += 1
    }
    .task(id: store.studio.s("run") + String(store.pictureCues.isEmpty)) {
      guard let item = player.currentItem, !store.studio.s("run").isEmpty || !store.pictureCues.isEmpty,
            let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
      item.select(nil, in: group)
    }
    .onChange(of: mode) { [old = mode] value in
      if old != "hidden" { options.lastMode = old }
      guard let item = player.currentItem else { return }
      Task {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
        if value == "hidden" || !store.studio.s("run").isEmpty || !store.pictureCues.isEmpty { item.select(nil, in: group) }
        else if old == "hidden" { item.selectMediaOptionAutomatically(in: group) }
      }
    }
    .onChange(of: voiceOver) { if $0 { controls = true } }
    .onDisappear {
      if accelerating && fast.active.timeControlStatus != .paused { fast.play(speed, store: store) }
    }
    .task(id: autoHide ? revision : -1) {
      guard autoHide else { return }
      try? await Task.sleep(for: .seconds(3.2))
      if !Task.isCancelled { controls = false }
    }
  }
}

struct QuickPlaybackSpeed: View {
  let rate: Double
  let cycle: () -> Void
  var body: some View {
    Button(action: cycle) {
      Text(rate.formatted() + "×").font(.caption.monospacedDigit().weight(.semibold))
        .fixedSize().frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }.accessibilityLabel("Playback speed").accessibilityValue(rate.formatted() + "×")
  }
}

/// Brightness and volume read the same in the player and over a web page.
struct LevelFeedback: View {
  let text: String
  var body: some View {
    Text(text).font(.subheadline.bold()).monospacedDigit().foregroundStyle(.white)
      .padding(.horizontal, 14).padding(.vertical, 7)
      .background(.black.opacity(0.68), in: Capsule()).padding(.top, 12).allowsHitTesting(false)
  }
}

struct ZoomFeedback: View {
  let percent: Int
  let pinching: Bool
  @State private var showing = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Text(verbatim: String(percent) + "%").font(.subheadline.monospacedDigit().weight(.semibold))
      .foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 7)
      .background(.black.opacity(0.72), in: Capsule())
      .overlay { Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.75) }
      .padding(.top, 60)
      .opacity(showing ? 1 : 0).allowsHitTesting(false).accessibilityHidden(!showing)
      .accessibilityIdentifier("player.zoomFeedback")
      .task(id: pinching) {
        if pinching { showing = true }
        else if showing {
          try? await Task.sleep(for: .milliseconds(580))
          if !Task.isCancelled { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { showing = false } }
        }
      }
  }
}
