import SwiftUI

@MainActor
final class LibraryStore: ObservableObject {
  @Published var packDownload = PackDownload.restored()
  @Published var playbackPreparation: PlaybackPreparation?
  var downloadingPack: Bool { packDownload?.paused == false }

  @Published var state: Record = [:]
  var webAudio: WebCapture?
  var webLive: Bool { selected?.n("webLive") == 1 }
  var previousWebRun: String?
  var webCaptionSource: String { selected?.s("webCaptionSource") ?? "" }
  @Published var openingCover: CoverOpening?
  @Published var selected: Record?
  @Published var sourceTracks = [Record]()
  /// The track that is being drawn while `pictureCues` has any.
  private(set) var pictureTrack = ""
  @Published var pictureCues = [Record]()
  @Published private var choosingTrack = false

  func chooseTrack(_ track: Record) {
    guard let item = selected, !hasActiveTask else { return }
    let revision = subtitleRevision
    choosingTrack = true
    Task {
      defer { if id == item.identifier { choosingTrack = false } }
      let result = try? await SourceTracks.load(item, track: track, manual: true)
      guard revision == subtitleRevision else { return }
      if let rows = result?.list("pictures"), !rows.isEmpty {
        pictureCues = rows
        pictureTrack = SubtitleSource.key(track)
      } else if result?.n("saved") == 1 {
        pictureCues = []
        update("studio", trackChanged: true)
      } else { note = AppLanguage.text("This subtitle track is unavailable.") }
    }
  }
  @Published private var subtitleView = SubtitleSnapshot()
  var studio: Record { subtitleView.studio }
  var timeline: SubtitleTimeline { subtitleView.timeline }
  private var activeRead: UUID?
  private var subtitleRevision = 0
  @Published var captionProgress = CaptionProgress()
  @Published private(set) var cloudEnabled = CloudConsent.active
  @Published var cloudFailures = CloudFailures()
  var cloudSession: CloudSession?

  func setCloudEnabled(_ enabled: Bool) {
    cloudSession?.cancel()
    cloudEnabled = enabled
    CloudConsent.save(enabled)
  }
  @Published var note = ""
  @Published private var inferring = false
  var captionActive: Bool {
    listening || cloudSession?.mediaID == id || (inferring && translationMedia == id && !id.isEmpty)
  }
  private var following = false
  let playbackCaptions = PlaybackCaptions()
  @Published var autoOffer: [Record] = []
  var playableMedia: [Record] { media + state.list("streams") }
  var playbackHistory: [Record] {
    playableMedia.filter { $0.n("playedOrder") > 0 }.sorted { $0.n("playedOrder") > $1.n("playedOrder") }
  }
  private var recorded = false
  func recordPlayback(_ key: String) {
    guard !recorded, key == id else { return }
    recorded = true
    change("played", ["id": key])
  }
  @Published private(set) var generating = false

  var autoTranslate: Bool { SubtitlePreferences().autoTranslate }
  var canAutoTranslate: Bool {
    autoTranslate && studio.n("translationPaused") == 0
      && (!cloudEnabled || cloudFailures.count(run: studio.s("run"), target: translationTarget) == 0)
  }

  func beginCaptions(_ bilingual: Bool, follow: Bool, generate: Bool = false) {
    if generate { pictureCues = [] }
    generating = generate
    playbackPreparation = nil
    autoOffer = []
    playbackCaptions.afterRecognition(translate: !bilingual && autoTranslate, live: webLive)
    following = follow
    captionProgress = CaptionProgress()
  }

  private(set) var playbackMs = 0
  var playbackDuration = 0
  var onWindowSeek: ((Int) -> Void)?
  var onWindowReady: ((Int) -> Void)?
  private var translationSession = ""
  private var translationMedia = ""
  private var lastSample: TimeInterval?
  var captionPosition: Int { max(0, playbackMs - studio.n("offset")) }
  private var lastPriority = 0
  private var priorityRevision = 0

  func playbackPosition(_ mediaID: String, _ ms: Int) {
    guard mediaID == id else { return }
    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = Int((now - (lastSample ?? now)) * 1000)
    lastSample = now
    let seek = CaptionScheduling.isSeek(from: playbackMs, to: ms, elapsedMs: elapsed)
    playbackMs = max(0, ms)
    let position = captionPosition
    if seek { onWindowSeek?(position) }
    guard mediaID == translationMedia, !translationSession.isEmpty else { return }
    guard seek || position < lastPriority || position - lastPriority >= 250 else { return }
    lastPriority = position
    priorityRevision += 1
    let args: Record = ["session": translationSession, "position": position, "revision": priorityRevision]
    launch { _ = try await Core.call("translationPosition", args) }
  }

  @Published var listening = false
  @Published var busy = ""
  @Published private(set) var stopping = false
  let playbackTraffic = PlaybackTraffic()
  @Published var streamCache: PlaybackDownload?
  @Published var transfers = [PlaybackDownload]()
  var pendingPlayback: String?
  var saving: PlaybackDownload? {
    transfers.first { $0.source.absoluteString == selected?.s("url") || (!id.isEmpty && $0.mediaID == id) }
  }
  var downloadPercent: Int { saving?.percent ?? 0 }
  var canDownload: Bool {
    let limit = max(1, min(6, UserDefaults.standard.object(forKey: "videoLimit") as? Int ?? 3))
    return transfers.filter { !$0.completed && !$0.queued }.count < limit
  }
  @Published var progress: Double = 0
  @Published var seriesArtwork = Set<String>()
  var checkedSeriesArtwork = false
  @Published var coverRevision = 0
  @Published var hiddenBookmarks = Set(UserDefaults.standard.stringArray(forKey: "hiddenBookmarks") ?? []) {
    didSet { UserDefaults.standard.set(Array(hiddenBookmarks), forKey: "hiddenBookmarks") }
  }
  @Published var webTabs = LibraryStore.restoredTabs()
  @Published var browser: BrowserPage?
  @Published var copyOffer: OriginalVideo?
  private var job: Task<Void, Never>?
  var taskRunning: Bool { job != nil }
  var media: [Record] { state.list("media") }
  var models: [Record] { state.list("models") }
  var translationPrompt: String {
    let prefs = UserDefaults.standard
    guard prefs.bool(forKey: "promptEnabled") else { return "" }
    return (prefs.string(forKey: "translationPrompt") ?? state.s("faithfulPrompt"))
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
  var id: String { selected?.identifier ?? "" }
  let manager = FileManager.default
  init() {
    do {
      for path in ["media", "incoming", "models"] {
        var url = Core.root.appending(path: path)
        try manager.createDirectory(at: url, withIntermediateDirectories: true)
        if path != "media" {
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try url.setResourceValues(values)
        }
      }
      if let key = UserDefaults.standard.string(forKey: "transientPreview") {
        cleanDownload(key)
        UserDefaults.standard.removeObject(forKey: "transientPreview")
      }
      if let key = UserDefaults.standard.string(forKey: "finishedPreview") {
        cleanDownload(key)
        UserDefaults.standard.removeObject(forKey: "finishedPreview")
      }
      launch {
        if !UserDefaults.standard.bool(forKey: "sharedTranslationV1") {
          if self.cloudEnabled {
            if let profile = try? await CloudVault.shared.profile() {
              SubtitlePreferences().shareTranslationSettings(legacy: profile.options)
            } else {
              self.setCloudEnabled(false)
              self.note = CloudIssue.storage.localizedDescription
            }
          } else {
            SubtitlePreferences().shareTranslationSettings(legacy: nil)
          }
        }
        try await self.reload()
        SubtitlePreferences().reconcile(catalog: self.models, packs: self.state.list("modelPacks"))
        if let pending = self.packDownload, self.setup(pending.id) == nil {
          self.discardPausedSetup()
        }
        _ = try await Core.call("migrate")
        #if DEBUG && targetEnvironment(simulator)
          try await ViewingFixture.installIfRequested()
        #endif
        try await self.reload()
      }
    } catch { note = failureMessage(error) }
  }
  func reload() async throws {
    state = try await Core.call("state", ["preferCN": Locale.current.region?.identifier == "CN"])
    await reconcileSeriesArtwork()
  }
  func launch(_ work: @escaping () async throws -> Void) {
    Task {
      do { try await work() } catch { note = failureMessage(error) }
    }
  }
  func change(_ op: String, _ args: Record = [:]) {
    launch {
      _ = try await Core.call(op, args)
      try await self.reload()
    }
  }
  func select(_ source: Record, original: OriginalVideo? = nil) {
    pendingPlayback = nil
    let switching = selected != nil && source.identifier != id
    if !id.isEmpty, !switching, !webLive, source.n("webLive") != 1,
       source.s("webCaptionSource").isEmpty, selected?.n("browserMedia") != 1,
       !webCaptionSource.isEmpty || selected?.s("kind") == "online_stream" || captionActive {
      // Hand the same timeline to the native player without resetting the clock or subtitles.
      selected?["position"] = playbackMs
      selected?.removeValue(forKey: "webCaptionSource")
      if !source.s("preview").isEmpty {
        selected?["preview"] = source.s("preview")
        selected?.removeValue(forKey: "waitingForCache")
      }
      browser?.suspendForPlayer()
      return
    }
    if switching && (listening || following || cloudSession != nil) { cancel() }
    if switching { releasePlaybackDownload() }
    playbackPreparation = nil
    if source.s("webCaptionSource").isEmpty { browser?.suspendForPlayer() }
    var item = source
    if let original { item["original"] = original }
    if let cache = streamCache, cache.source.absoluteString != item.s("url") || item.s("kind") != "online_stream" || (item.n("webLive") == 1 && !item.s("webCaptionSource").isEmpty) {
      cache.worker?.cancel()
      streamCache = nil
    }
    if item.n("browserMedia") != 1 { prepareStream(&item) }
    recorded = false
    playbackCaptions.select(sameSeries: item.isEpisode && selected?.collectionID == item.collectionID)
    autoOffer = []
    lastSample = nil
    playbackMs = item.n("position")
    playbackDuration = item.n("duration")
    sourceTracks = []
    pictureCues = []
    choosingTrack = false
    previousWebRun = nil
    selected = item
    subtitleView = SubtitleSnapshot()
    update("studio")
  }
  func close() {
    pendingPlayback = nil
    webAudio?.end()
    webAudio = nil
    streamCache?.worker?.cancel()
    streamCache = nil
    releasePlaybackDownload()
    playbackPreparation = nil
    autoOffer = []
    if listening || following || cloudSession != nil { cancel() }
    sourceTracks = []
    pictureCues = []
    choosingTrack = false
    openingCover = nil
    selected = nil
    subtitleRevision += 1
    subtitleView = SubtitleSnapshot()
    launch { try await self.reload() }
  }
  func update(_ op: String, _ args: Record = [:], trackChanged: Bool = false) {
    if op != "studio" || !args.isEmpty {
      playbackPreparation = nil
      if cloudSession != nil || (op == "studio" && following) { cancel() }
    }
    let key = id
    subtitleRevision += 1
    let revision = subtitleRevision
    var request = args
    request["id"] = key
    request["target"] = UserDefaults.standard.string(forKey: "target") ?? "zh-CN"
    if op != "studio" && op != "import" {
      request["run"] = request["run"] ?? studio.s("run")
      request["translation"] = request["translation"] ?? studio.s("translation")
    }
    launch {
      if op == "studio", args.isEmpty, self.studio["rows"] == nil, let item = self.selected,
         let tracks = try? await SourceTracks.discover(item, target: self.translationTarget,
           transfer: self.streamCache ?? self.saving) {
        guard revision == self.subtitleRevision else { return }
        self.sourceTracks = tracks
        if item.n("tracks") == 0 {
          for track in tracks.prefix(8) where track.n("picture") == 0 && track.n("forced") == 0 {
            guard revision == self.subtitleRevision else { return }
            if let result = try? await SourceTracks.load(item, track: track, manual: false),
               result.n("saved") == 1 { break }
          }
        }
      }
      guard revision == self.subtitleRevision else { return }
      let view = try await SubtitleSnapshot.perform(op, request)
      if self.id == key && revision == self.subtitleRevision {
        if !args.isEmpty || op != "studio" { self.pictureCues = [] }
        self.subtitleView = view
        if ["clearTranslation", "deleteRun", "deleteTranslation"].contains(op) {
          self.cloudFailures.mark(0, run: request.s("run"), target: self.translationTarget)
        }
        if op == "import" || trackChanged {
          self.playbackCaptions.sourceReady(translate: self.autoTranslate)
          self.followPlayback(key, playing: false)
        }
      }
    }
  }
  /// A confirmed window supersedes an older poll. An unchanged payload can
  /// still confirm a resumed run whose source was already in the cache.
  func refreshSubtitles(_ key: String, confirmed: Bool = false) async throws {
    guard !key.isEmpty, key == id, confirmed || activeRead == nil else { return }
    let token = UUID()
    let revision = subtitleRevision
    activeRead = token
    defer { if activeRead == token { activeRead = nil } }
    let next = try await SubtitleSnapshot.poll(key, previous: subtitleView.reference)
    // An explicit Stop still needs the last committed rows and their undo flags.
    if !confirmed { try Task.checkCancellation() }
    guard activeRead == token, revision == subtitleRevision, key == id else { return }
    if let next { subtitleView = next }
    if next != nil || confirmed { cloudSession?.observe(studio, confirmed: confirmed) }
  }

  func perform(_ label: String, translating: Bool = false, _ work: @escaping () async throws -> Void) {
    guard job == nil else {
      note = AppLanguage.text("Wait for the current task to finish.")
      return
    }
    busy = label
    progress = 0
    let taskMedia = id
    let initialRevision = subtitleRevision
    job = Task {
      Diagnostics.event("task.started")
      let poll = Task {
        try await pollCaptionTask(translating: translating) { self.inferring }
      }
      do {
        try await work()
        await cloudSession?.finish()
        if Task.isCancelled || cloudSession?.cancelled == true {
          Diagnostics.event("task.cancelled")
        } else {
          Diagnostics.event(cloudSession?.failed == true ? "task.failed" : "task.completed")
        }
      } catch {
        cloudSession?.cancel()
        await cloudSession?.finish()
        Diagnostics.event(Task.isCancelled ? "task.cancelled" : "task.failed", code: (error as NSError).code)
        if !Task.isCancelled { note = failureMessage(error) }
      }
      cloudSession = nil
      inferring = false
      translationSession = ""
      poll.cancel()
      try? await reload()
      // Closing, reselecting the same media or changing versions owns its own
      // refresh. A late task must not replace the user's newer selection.
      if id == taskMedia, initialRevision == subtitleRevision {
        try? await refreshSubtitles(taskMedia, confirmed: true)
      }
      generating = false
      following = false
      stopping = false
      busy = ""
      job = nil
      startPreparedPlayback()
    }
  }
  func cancel() {
    guard let job, !stopping else { return }
    stopping = true
    playbackCaptions.stop()
    cloudSession?.cancel()
    job.cancel()
    if cloudSession?.watch != false {
      Task { _ = try? await Core.call("cancel") }
    }
  }

  var hasActiveTask: Bool { job != nil || choosingTrack || (selected != nil && studio["rows"] == nil) }

  func markInference(_ key: String) {
    translationMedia = key
    inferring = true
  }

  func prepareTranslation(_ key: String, session: String = UUID().uuidString) -> (String, Int) {
    translationMedia = key
    translationSession = session
    lastPriority = key == id ? max(0, playbackMs - studio.n("offset")) : 0
    return (translationSession, lastPriority)
  }
}
