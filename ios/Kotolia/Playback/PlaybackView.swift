import AVKit
import Combine
import SwiftUI

// Keep the fullscreen session when changing episodes, while replacing the player and timeline.
struct PlaybackHost: View {
  @EnvironmentObject private var store: LibraryStore
  let media: Record
  @State private var fullscreenChoice: Bool?
  @StateObject private var orientation = PlaybackOrientation()

  private var title: String {
    guard media.isEpisode else { return media.s("title") }
    return media.displayTitle + " · " + String(format: AppLanguage.text("Episode %d"), media.n("episode"))
  }

  var body: some View {
    CoverTransition(opening: store.openingCover, finish: { store.openingCover = nil }) {
      NavigationStack {
        PlaybackView(media: media, fullscreenChoice: $fullscreenChoice, orientation: orientation)
          .navigationTitle(title)
          .navigationBarTitleDisplayMode(.inline)
          .toolbarBackground(Color(uiColor: .systemBackground), for: .navigationBar)
          .toolbarBackground(.visible, for: .navigationBar)
      }
    }
    .id(media.identifier)
    .onDisappear { orientation.leave(restore: true) }
  }
}

struct PlaybackView: View {
  let media: Record
  @EnvironmentObject var store: LibraryStore
  @Environment(\.scenePhase) private var scene
  @Environment(\.colorScheme) private var colorScheme
  @StateObject private var fast = HLSFastPlayback()
  private var player: AVPlayer { fast.player }
  @State private var failed = false
  @State private var time = 0
  @State private var duration = 0
  @State private var lastSave = 0
  @State private var cursor = SubtitleCursor()
  @State private var options = PlaybackOptions()
  @Binding var fullscreenChoice: Bool?
  @State private var initialFullscreen: Bool?
  private var fullscreen: Bool { fullscreenChoice ?? initialFullscreen ?? (media.n("tracks") == 0) }
  private var loaded: Bool { store.studio["rows"] != nil }
  private var hasSubtitles: Bool {
    !store.timeline.rows.isEmpty || !store.pictureCues.isEmpty || (!loaded && media.n("tracks") > 0)
  }
  @State private var generationPrompt = false
  private func resolveOpeningLayout() {
    guard loaded, initialFullscreen == nil else { return }
    initialFullscreen = !hasSubtitles
  }
  @ObservedObject var orientation: PlaybackOrientation
  @AppStorage("autoPlayNext") private var autoPlayNext = true
  @State private var edit: EditItem?
  private let clock = Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()
  private var live: Bool {
    online && (store.streamCache?.live == true ||
      (player.currentItem?.status == .readyToPlay && player.currentItem?.duration.isIndefinite == true))
  }
  var online: Bool { media.s("kind") == "online_stream" }
  var url: URL? {
    if !media.s("waitingForCache").isEmpty { return nil }
    if online { return try? webURL(media.s("preview").isEmpty ? media.s("url") : media.s("preview")) }
    if let original = media["original"] as? OriginalVideo { return original.url }
    let path = media.s("path")
    guard !path.contains(".."), !path.hasPrefix("/") else { return nil }
    return Core.root.appending(path: path)
  }
  var offset: Int { store.studio.n("offset") }
  var selection: CueSelection { store.timeline.selection(at: time - offset) }
  @State private var recentLive = ""
  @State private var expires = Date.distantPast
  var caption: String {
    if store.webLive {
      guard expires > Date(), fast.active.timeControlStatus == .playing, let last = store.timeline.rows.last else { return "" }
      return SubtitleTimeline.text(last, mode: options.mode == "hidden" ? "bilingual" : options.mode)
    }
    return selection.active.prefix(2).map { SubtitleTimeline.text(store.timeline.rows[$0], mode: options.mode) }
      .joined(separator: "\n")
  }
  func seek(_ ms: Int) {
    let ms = max(0, duration > 0 ? min(ms, duration) : ms)
    store.playbackPosition(media.identifier, ms)
    let restart = fast.queue != nil || fast.preparing
    fast.stop(sync: false)
    player.seek(
      to: CMTime(value: CMTimeValue(max(0, ms)), timescale: 1000), toleranceBefore: .zero,
      toleranceAfter: .zero)
    if restart { fast.play(options.speed, store: store) }
  }
  func save() {
    guard duration > 0 else { return }
    let args: Record = [
      "id": media.identifier, "position": time >= duration - 500 ? 0 : time, "duration": duration,
    ]
    lastSave = time
    store.launch {
      _ = try await Core.call("position", args)
      if store.id != media.identifier { try await store.reload() }
    }
  }
  private func picture(divided: Bool = false) -> some View {
    let seekable = !online || player.currentItem?.seekableTimeRanges.isEmpty == false
    return PlayerSurface(fast: fast, time: time, duration: duration,
                         caption: caption, seekable: seekable, divided: divided,
                         options: $options, fullscreen: Binding(get: { fullscreen }, set: { fullscreenChoice = $0 }),
                         orientation: orientation, seek: seek, hasSubtitles: hasSubtitles,
                         back: back, requestCaptions: requestCaptions)
      .zIndex(1)
  }

  private func requestCaptions() {
    if store.captionActive || store.playbackDownload != nil { fullscreenChoice = false }
    else if store.hasActiveTask { store.note = AppLanguage.text("Wait for the current task to finish.") }
    else { generationPrompt = true }
  }

  private func back() {
    if options.drawer { options.drawer = false }
    else if options.adjustingBox { options.adjustingBox = false }
    else if fullscreen && hasSubtitles { fullscreenChoice = false }
    else { store.close() }
  }

  private func isDivided(_ frame: GeometryProxy) -> Bool {
    if #available(iOS 27.1, *) { return frame.activeDivision != nil }
    return false
  }

  private func enterFullscreen() {
    orientation.enterFullscreen(defaultDirection: ScreenDirection.saved(),
                                video: player.currentItem?.presentationSize ?? .zero)
  }

  private var subtitles: some View {
    VStack(spacing: 0) {
      if failed { Text("The system player can’t open this video.").foregroundStyle(.red).padding(6) }
      if !fullscreen { PlaybackEpisodes(media: media) }
      StudioBar(media: media, time: time, mode: $options.mode) {
        fast.pause()
        edit = EditItem(row: [
          "start": max(0, time - offset), "end": max(0, time - offset) + 2500,
        ])
      }
      if store.timeline.rows.isEmpty {
        Spacer()
        Image(systemName: "captions.bubble").font(.largeTitle).foregroundStyle(.secondary)
        Text(online ? AppLanguage.text("Start transcription or import subtitles") : AppLanguage.text("Create or import subtitles, then tap a line to jump to it."))
          .font(.subheadline).foregroundStyle(.secondary).padding(10)
        Spacer()
      } else {
        SubtitleList(timeline: store.timeline, selection: selection, offset: offset,
                     mode: options.mode, cursor: $cursor) { position in
          seek(position)
          fast.play(options.speed, store: store)
        } edit: { row in
          fast.pause()
          edit = EditItem(row: row)
        }
      }
    }
  }

  @ViewBuilder private func panes(_ frame: GeometryProxy, divided: Bool) -> some View {
    if #available(iOS 27.1, *), divided {
      // Keep controls off an active hinge, even in full screen. The player
      // and transcription session belong to this screen, not either pane.
      ArrangementView {
        picture(divided: true)
          .overlay { drawer }
      } secondary: {
        subtitles
          .environment(\.colorScheme, fullscreen ? .dark : colorScheme)
      }
      .arrangementViewStyle(.split)
      .background(fullscreen ? Color.black : Color(uiColor: .systemBackground))
    } else if fullscreen {
      picture()
    } else {
      // The system split style can collapse the second pane at compact
      // heights. Keep subtitles reachable in a flat landscape window.
      let wide = frame.size.width >= 600 && frame.size.width > frame.size.height
      let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
      let height = min(frame.size.height * 0.52, frame.size.width * 9 / 16)
      layout {
        picture().frame(width: wide ? frame.size.width / 2 : nil, height: wide ? nil : height)
        subtitles.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
  }

  private var drawer: some View {
    PlaybackDrawer(options: $options, media: media, fullscreen: fullscreen, live: live, player: fast.active) {
      fullscreenChoice = false
    }
  }

  var body: some View {
    GeometryReader { frame in
      let divided = isDivided(frame)
      panes(frame, divided: divided)
        .overlay {
          if !divided { drawer }
        }
        .onAppear {
          resolveOpeningLayout()
          if fullscreen && !divided { enterFullscreen() }
        }
        .onChange(of: loaded) { _ in resolveOpeningLayout() }
        .onChange(of: fullscreen) { active in
          if !active { options.setZoom(options.zoomBeforePinch ?? options.zoom) }
        }
        .onChange(of: fullscreen && !divided) { active in
          if active { enterFullscreen() }
          else { orientation.leave(restore: !divided) }
        }
    }
    .background(PlaybackWindow(orientation: orientation))
    .background(fullscreen ? Color.black.ignoresSafeArea() : Color.clear.ignoresSafeArea())
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        PlaybackActions(media: media, live: live)
      }
      ToolbarItem(placement: .cancellationAction) {
        Button(action: back) { Label("Back", systemImage: "chevron.backward") }
      }
    }
    .accessibilityAction(.escape) { back() }
    .modifier(PlayerCaptionPrompt(presented: $generationPrompt, mode: $options.mode, media: media, time: time))
    .onChange(of: hasSubtitles) { available in
      if available { generationPrompt = false }
    }
    .toolbar(fullscreen ? .hidden : .visible, for: .navigationBar)
    .statusBarHidden(fullscreen)
    .alert("Download offline subtitle models?", isPresented: Binding(
      get: { !store.autoOffer.isEmpty }, set: { _ in }
    )) {
      Button("Download and start") { store.resolveOffer(true) }
      Button("Not now", role: .cancel) { store.resolveOffer(false) }
    } message: {
      let size = sizeLabel(store.autoOffer.reduce(0) { $0 + $1.n("size") })
      if store.cloudEnabled {
        Text(String(format: AppLanguage.text("Download %@ for on-device speech recognition. Cloud translation sends only subtitle text and instructions."), size))
      } else {
        Text(String(format: AppLanguage.text("Download %@ to continue automatically. Videos and subtitles stay on your device."), size))
      }
    }
    .sheet(item: $edit) { entry in EditorView(item: entry) }
    .task(id: url) {
      guard media.s("waitingForCache").isEmpty else { return }
      guard let url else {
        failed = true
        return
      }
      Diagnostics.event(url.isFileURL ? "player.open_local" : "player.open_remote")
      let playerItem = AVPlayerItem(url: url)
      playerItem.add(AVPlayerItemVideoOutput(pixelBufferAttributes: nil))
      fast.stop(sync: false)
      player.replaceCurrentItem(with: playerItem)
      if fullscreen && orientation.direction == .video { enterFullscreen() }
      let start = time > 0 ? time : media.n("position")
      if start > 0 && !live && !store.webLive { seek(start) }
      fast.play(options.speed, store: store)
    }
    .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)
      .receive(on: RunLoop.main)) { notification in
      guard let ended = notification.object as? AVPlayerItem, player.currentItem === ended,
            store.id == media.identifier else { return }
      time = duration
      guard autoPlayNext, scene == .active, edit == nil, !options.adjustingBox, store.autoOffer.isEmpty,
            let next = EpisodeQueue.next(after: media, in: store.media) else { return }
      store.openMedia(next)
    }
    .onReceive(clock) { _ in
      if fast.active.timeControlStatus == .playing { store.recordPlayback(media.identifier) }
      if fullscreen && orientation.pending != nil {
        orientation.applyPending(video: player.currentItem?.presentationSize ?? .zero)
      }
      let seconds = fast.seconds
      let length = player.currentItem?.duration.seconds ?? 0
      if online, let current = fast.active.currentItem {
        let playhead = fast.active.currentTime()
        let end = current.loadedTimeRanges.map { $0.timeRangeValue }
          .first { $0.containsTime(playhead) }?.end.seconds ?? playhead.seconds
        let low = end - playhead.seconds < 4 * Double(fast.active.rate) && (!length.isFinite || end < length - 0.15)
        store.playbackTraffic.update(fast.active.timeControlStatus == .waitingToPlayAtSpecifiedRate ||
          (fast.active.timeControlStatus == .playing && low), feedingPlayer: !media.s("preview").isEmpty)
      }
      if seconds.isFinite && seconds < 1e10 {
        time = Int(max(0, seconds) * 1000)
        store.playbackPosition(media.identifier, time)
      }
      if store.webLive {
        store.followPlayback(media.identifier, playing: fast.active.timeControlStatus == .playing)
        if let previous = store.previousWebRun, previous != store.studio.s("run"), let last = store.timeline.rows.last {
          let key = String(last.n("start")) + last.s("translation")
          if recentLive != key { recentLive = key; expires = Date().addingTimeInterval(5.5) }
        }
      } else if length.isFinite && length > 0 && length < 1e10 {
        duration = Int(length * 1000)
        store.playbackDuration = duration
        if player.currentItem?.status == .readyToPlay {
          store.followPlayback(media.identifier, playing: fast.active.timeControlStatus == .playing)
        }
      }
      if abs(time - lastSave) > 5000 { save() }
    }
    .onReceive(
      player.publisher(for: \.currentItem).compactMap { $0 }
        .map { $0.publisher(for: \.status) }.switchToLatest()
    ) { status in
      failed = status == .failed
      if failed { Diagnostics.event("player.failed", code: (player.currentItem?.error as NSError?)?.code ?? 0) }
      if status == .readyToPlay { Diagnostics.event("player.ready") }
    }
    .onChange(of: scene) {
      if $0 == .background {
        fast.pause()
        save()
      }
    }
    .onDisappear {
      Diagnostics.event("player.close")
      save()
      fast.stop(sync: false)
      player.pause()
      player.replaceCurrentItem(with: nil)
    }
  }
}
