import AVKit
import Combine
import SwiftUI

// Keep the fullscreen session when changing episodes, while replacing the player and timeline.
struct PlaybackHost: View {
  @EnvironmentObject private var store: LibraryStore
  let media: MediaRecord
  @State private var fullscreenChoice: Bool?
  @State private var room = FilmRoom()
  @StateObject private var orientation = PlaybackOrientation()

  private var title: String {
    guard media.row.isEpisode else { return media.row.displayTitle }
    return media.row.displayTitle + " · " + String(format: AppLanguage.text("Episode %d"), media.episode)
  }

  var body: some View {
    CoverTransition(opening: store.openingCover, room: room.wall, finish: { store.openingCover = nil }) {
      NavigationStack {
        PlaybackView(media: media, room: room, fullscreenChoice: $fullscreenChoice, orientation: orientation)
          .navigationTitle(title)
          .navigationBarTitleDisplayMode(.inline)
          .toolbarBackground(.hidden, for: .navigationBar)
          .toolbarColorScheme(.dark, for: .navigationBar)
      }
      .environment(\.colorScheme, .dark).environment(\.filmRoom, room).tint(room.accent)
    }
    .id(media.id)
    .onAppear {
      let tone = VideoCover.knownTone(media.row, revision: store.coverRevision) ?? store.openingCover.flatMap { Ambient($0.image) }
      if let tone { room = FilmRoom(tone) }
    }
    .task(id: media.id) {
      let tone = await VideoCover.tone(media.row, revision: store.coverRevision)
      if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.5)) { room = FilmRoom(tone ?? Ambient()) } }
    }
    .onDisappear { orientation.leave(restore: true) }
  }
}

/// During a presentation or rotation the proposed page can be smaller than its insets.
struct PlaybackPaneLayout {
  let wide: Bool
  let picture: CGSize
  let paneWidth: CGFloat?
  let paneHeight: CGFloat?

  init(page: CGSize, spread: Spread?, crease: CGRect?) {
    func extent(_ value: CGFloat) -> CGFloat { value.isFinite ? max(0, value) : 0 }
    wide = spread != nil || (crease == nil && page.width >= 600 && page.width > page.height)
    paneWidth = spread.map { extent($0.seam) }
    paneHeight = crease.map { extent($0.minY) }
    let width = extent(spread.map { $0.seam - $0.margin - 24 } ?? (wide ? page.width * 0.56 : page.width - 24))
    let height = extent(wide ? page.height : paneHeight.map { $0 - 8 } ?? page.height * 0.52)
    picture = CGSize(width: width, height: min(height, width * 9 / 16))
  }
}

struct PlaybackView: View {
  let media: MediaRecord
  let room: FilmRoom
  @EnvironmentObject var store: LibraryStore
  @Environment(\.scenePhase) private var scene
  @Environment(\.horizontalSizeClass) private var widthClass
  @Environment(\.barsBeside) private var barsBeside
  /// The screen is half folded, so the film shares it with its lines whatever was chosen.
  @State private var bent = false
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
  private var fullscreen: Bool { fullscreenChoice ?? initialFullscreen ?? (!media.hasSubtitleVersions) }
  private var loaded: Bool { store.subtitleSnapshot.isLoaded }
  private var hasSubtitles: Bool {
    !store.timeline.rows.isEmpty || !store.pictureCues.isEmpty || (!loaded && media.hasSubtitleVersions)
  }
  @State private var generationPrompt = false
  private func resolveOpeningLayout() {
    guard loaded, initialFullscreen == nil else { return }
    initialFullscreen = !hasSubtitles
  }
  @ObservedObject var orientation: PlaybackOrientation
  @AppStorage(.autoPlayNext) private var autoPlayNext: Bool
  @State private var edit: EditItem?
  private let clock = Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()
  private var live: Bool {
    online && (store.streamCache?.live == true ||
      (player.currentItem?.status == .readyToPlay && player.currentItem?.duration.isIndefinite == true))
  }
  var online: Bool { media.stream }
  var url: URL? {
    if media.isWaitingForCache { return nil }
    if online { return try? webURL(media.playbackURL) }
    if let original = media.original { return original.url }
    let path = media.path
    guard !path.contains(".."), !path.hasPrefix("/") else { return nil }
    return Core.root.appending(path: path)
  }
  var offset: Int { store.subtitleSnapshot.offsetMs }
  var selection: CueSelection { store.timeline.selection(at: time - offset) }
  @State private var recentLive = ""
  @State private var expires = Date.distantPast
  var captions: [CaptionLine] {
    if store.webLive {
      guard expires > Date(), fast.active.timeControlStatus == .playing, !store.timeline.rows.isEmpty else { return [] }
      return store.timeline.captions([store.timeline.rows.count - 1], mode: options.mode == "hidden" ? "bilingual" : options.mode)
    }
    return store.timeline.captions(selection.active, mode: options.mode)
  }
  /// Lines are found exactly. A jump may land on a nearby frame, which is much faster to show.
  func seek(_ ms: Int, tolerance: Int = 0) {
    let ms = max(0, duration > 0 ? min(ms, duration) : ms)
    store.playbackPosition(media.id, ms)
    let restart = fast.queue != nil || fast.preparing
    fast.stop(sync: false)
    time = ms
    fast.seek(to: CMTime(value: CMTimeValue(ms), timescale: 1000), tolerance: CMTime(value: CMTimeValue(tolerance), timescale: 1000))
    if restart { fast.play(options.speed, store: store) }
  }
  func save() {
    guard duration > 0 else { return }
    let command = CoreCommand.position(media.id, at: time >= duration - 500 ? 0 : time, duration: duration)
    lastSave = time
    store.launch {
      _ = try await Core.call(command)
      if store.id != media.id { try await store.reload() }
    }
  }
  private func picture(divided: Bool = false, bleed: PictureBleed = PictureBleed()) -> some View {
    let seekable = !online || player.currentItem?.seekableTimeRanges.isEmpty == false
    return PlayerSurface(fast: fast, time: time, duration: duration,
                         captions: captions, seekable: seekable, divided: divided, bleed: bleed,
                         options: $options, fullscreen: Binding(get: { fullscreen && !divided }, set: { fullscreenChoice = $0 }),
                         orientation: orientation, seek: { seek($0, tolerance: 400) }, hasSubtitles: hasSubtitles,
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
    else if fullscreen && !bent && hasSubtitles { fullscreenChoice = false }
    else { store.close() }
  }

  private func enterFullscreen() {
    orientation.enterFullscreen(defaultDirection: ScreenDirection.saved(),
                                video: player.currentItem?.presentationSize ?? .zero)
  }

  private var subtitles: some View {
    VStack(spacing: 0) {
      if failed { Text("The system player can’t open this video.").foregroundStyle(.red).padding(6) }
      if (!fullscreen || bent) && !cursor.typing { PlaybackEpisodes(media: media) }
      StudioBar(media: media, time: time, mode: $options.mode, cursor: $cursor) {
        fast.pause()
        edit = EditItem(row: .draft(at: time - offset))
      }
      if !store.timeline.rows.isEmpty {
        SubtitleList(timeline: store.timeline, selection: selection, offset: offset,
                     mode: options.mode, cursor: $cursor) { position in
          seek(position)
          fast.play(options.speed, store: store)
        } edit: { row in
          fast.pause()
          edit = EditItem(row: row)
        }.ignoresSafeArea(.container, edges: .bottom)
      }
    }
  }

  @ViewBuilder private func panes(_ frame: GeometryProxy, divided: Bool) -> some View {
    if fullscreen && !divided {
      picture(bleed: PictureBleed(frame.safeAreaInsets, clear: barsBeside && !frame.isOccluded))
    } else {
      // An open screen holds the film on one page and its lines on the other. Bending it only moves the margins.
      let spread = frame.spread(widthClass), crease = frame.crease
      let panes = PlaybackPaneLayout(page: frame.size, spread: spread, crease: crease)
      let layout = panes.wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
      let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
      layout {
        picture(divided: divided).clipShape(shape).frame(width: panes.picture.width, height: panes.picture.height)
          .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
          .frame(width: panes.paneWidth, height: panes.paneHeight)
          .frame(maxHeight: panes.wide ? .infinity : nil, alignment: spread == nil && frame.size.height > 600 ? .top : .center)
        subtitles.frame(maxWidth: .infinity, maxHeight: .infinity)
          .padding(.leading, spread?.margin ?? 0).padding(.top, crease?.height ?? 0)
      }
    }
  }

  private var drawer: some View {
    PlaybackDrawer(options: $options, media: media, fullscreen: fullscreen && !bent, live: live, player: fast.active) {
      fullscreenChoice = false
    }
  }

  var body: some View {
    GeometryReader { frame in
      let divided = frame.activeDivision != nil
      panes(frame, divided: divided)
        .overlay {
          // Below a crease the panel has the lower half to itself.
          drawer.padding(.top, frame.crease?.maxY ?? 0)
        }
        .onChange(of: divided) { bent = $0 }
        .onAppear {
          bent = divided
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
    .background(FilmGlow(media: media, room: room, fullscreen: fullscreen && !bent))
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
    .toolbar(fullscreen && !bent ? .hidden : .visible, for: .navigationBar)
    .statusBarHidden(fullscreen && !bent)
    .alert("Download offline subtitle models?", isPresented: Binding(
      get: { !store.autoOffer.isEmpty }, set: { _ in }
    )) {
      Button("Download and start") { store.resolveOffer(true) }
      Button("Not now", role: .cancel) { store.resolveOffer(false) }
    } message: {
      let size = sizeLabel(store.autoOffer.reduce(0) { $0 + $1.transferBytes })
      if store.cloudEnabled {
        Text(String(format: AppLanguage.text("Download %@ for on-device speech recognition. Cloud translation sends only subtitle text and instructions."), size))
      } else {
        Text(String(format: AppLanguage.text("Download %@ to continue automatically. Videos and subtitles stay on your device."), size))
      }
    }
    .sheet(item: $edit) { entry in EditorView(item: entry) }
    .task(id: url) {
      guard !media.isWaitingForCache else { return }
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
      let start = time > 0 ? time : media.position
      if start > 0 && !live && !store.webLive { seek(start) }
      fast.play(options.speed, store: store)
    }
    .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)
      .receive(on: RunLoop.main)) { notification in
      guard let ended = notification.object as? AVPlayerItem, player.currentItem === ended,
            store.id == media.id else { return }
      time = duration
      guard autoPlayNext, scene == .active, edit == nil, !options.adjustingBox, store.autoOffer.isEmpty,
            let next = EpisodeQueue.next(after: media.row, in: store.media) else { return }
      store.openMedia(next)
    }
    .onReceive(clock) { _ in
      if fast.active.timeControlStatus == .playing { store.recordPlayback(media.id) }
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
          (fast.active.timeControlStatus == .playing && low), feedingPlayer: !media.preview.isEmpty)
        // On a slow download the system waits until the rest would play through, which can take minutes.
        if fast.queue == nil, options.speed <= 2, player.timeControlStatus == .waitingToPlayAtSpecifiedRate,
           player.reasonForWaitingToPlay == .toMinimizeStalls, end - playhead.seconds >= 5 * max(1, options.speed) {
          player.playImmediately(atRate: Float(options.speed))
        }
      }
      if seconds.isFinite && seconds < 1e10 {
        time = Int(max(0, seconds) * 1000)
        store.playbackPosition(media.id, time)
      }
      if store.webLive {
        store.followPlayback(media.id, playing: fast.active.timeControlStatus == .playing)
        if let previous = store.previousWebRun, previous != store.subtitleVersion.run, let last = store.timeline.rows.last {
          let key = String(last.startMs) + last.translation
          if recentLive != key { recentLive = key; expires = Date().addingTimeInterval(5.5) }
        }
      } else if length.isFinite && length > 0 && length < 1e10 {
        duration = Int(length * 1000)
        store.playbackDuration = duration
        if player.currentItem?.status == .readyToPlay {
          store.followPlayback(media.id, playing: fast.active.timeControlStatus == .playing)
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
