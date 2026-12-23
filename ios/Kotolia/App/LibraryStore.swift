import SwiftUI

@MainActor
final class LibraryStore: ObservableObject, CaptionHost {
  @Published var modelManager = ModelManager()

  @Published private(set) var state = LibrarySnapshot()
  var webAudio: WebCapture?
  var previousWebRun: String?
  @Published var openingCover: CoverOpening?
  @Published private(set) var selectedMedia: MediaRecord?
  @Published var subtitles = SubtitleSession()

  @Published var captionTask = CaptionTask()
  @Published private(set) var cloudEnabled = CloudConsent.active
  @Published var cloudFailures = CloudFailures()

  func setCloudEnabled(_ enabled: Bool) {
    cloudSession?.cancel()
    cloudEnabled = enabled
    CloudConsent.save(enabled)
  }
  @Published var note = ""
  let playbackCaptions = PlaybackCaptions()
  @Published var autoOffer: [ModelRecord] = []
  var playbackHistory: [MediaRecord] { MediaRecord.history(playableMedia) }
  private var playback = PlaybackClock()
  func recordPlayback(_ key: String) {
    guard key == id, playback.recordOnce() else { return }
    change(.played(key))
  }

  let preferences = SubtitlePreferences()

  func beginCaptions(_ operation: CaptionOperation, follow: Bool) {
    if operation.generatesTimeline { subtitles.clearPictures() }
    captionTask = CaptionTask(input: .preparing, media: id, generating: operation.generatesTimeline, following: follow)
    forgetPlaybackPreparation()
    autoOffer = []
    playbackCaptions.afterRecognition(translate: operation.allowsAutoTranslation && autoTranslate, live: webLive)
  }

  var playbackMs: Int { playback.position }
  var playbackDuration: Int {
    get { playback.duration }
    set { playback.duration = newValue }
  }
  var captionPosition: Int { playback.captionPosition(offset: subtitleSnapshot.offsetMs) }

  func playbackPosition(_ mediaID: String, _ ms: Int) {
    guard mediaID == id else { return }
    let seek = playback.sample(ms, now: ProcessInfo.processInfo.systemUptime)
    guard captionActive else { return }
    let position = captionPosition
    playback.syncCaptions(seek: seek, position: position, attempt: captionTask.attempt, launch: launch)
  }

  @Published var tasks = TaskCoordinator()
  @Published var downloads = DownloadManager()
  @Published var seriesArtwork = Set<String>()
  var checkedSeriesArtwork = false
  @Published var coverRevision = 0
  @Published var hiddenBookmarks = Set(UserDefaults.standard[.hiddenBookmarks]) {
    didSet { UserDefaults.standard[.hiddenBookmarks] = Array(hiddenBookmarks) }
  }
  @Published var webTabs = LibraryStore.restoredTabs()
  @Published var browser: BrowserPage?
  @Published var copyOffer: OriginalVideo?
  var id: String { selectedMedia?.id ?? "" }
  init() {
    do {
      try LibraryStartup.prepareDirectories(manager)
      cleanAbandonedPreviews()
      launch {
        do {
          try await LibraryStartup.migrateTranslationSettings(cloudEnabled: self.cloudEnabled)
        } catch {
          self.setCloudEnabled(false)
          self.note = CloudIssue.storage.localizedDescription
        }
        try await self.reload()
        SubtitlePreferences().reconcile(catalog: self.models, packs: self.state.modelPacks)
        if let pending = self.packDownload, self.setup(pending.id) == nil {
          self.discardPausedSetup()
        }
        _ = try await Core.call(.migrate)
        #if DEBUG && targetEnvironment(simulator)
          try await ViewingFixture.installIfRequested()
        #endif
        try await self.reload()
      }
    } catch { note = failureMessage(error) }
  }
  func reload() async throws {
    state = LibrarySnapshot(try await Core.call(.state(preferCN: Locale.current.region?.identifier == "CN")))
    await reconcileSeriesArtwork()
  }
  func launch(_ work: @escaping () async throws -> Void) {
    Task {
      do { try await work() } catch { note = failureMessage(error) }
    }
  }
  func attachPreview(_ session: PlaybackDownload) {
    guard let media = selectedMedia, media.cacheToken == session.token else { return }
    if session.live { relinquishLivePage(session.source) }
    selectedMedia = media.withPreview(session.endpoint, live: session.live)
  }

  func refreshSaving() { objectWillChange.send() }

  func finishCacheWait(_ token: String) {
    if selectedMedia?.cacheToken == token { selectedMedia = selectedMedia?.finishingWait(token) }
  }

  // A failed transfer can outlive its selection. Each resource has its own owner.
  func detachPreview(_ session: PlaybackDownload) {
    if pendingPlayback == session.token { pendingPlayback = nil }
    finishCacheWait(session.token)
    if selectedMedia?.usesPreview(session.endpoint) == true {
      selectedMedia = selectedMedia?.detachingPreview(session.endpoint, position: playbackMs)
    }
  }

  func select(_ source: Record, original: OriginalVideo?) {
    pendingPlayback = nil
    var row = source
    if let original { row["original"] = original }
    let next = MediaRecord(row: row)
    let switching = selectedMedia != nil && next.id != id
    if next.continuesTimeline(from: selectedMedia, captionsActive: captionActive) {
      // Hand the same timeline to the native player without resetting the clock or subtitles.
      selectedMedia = selectedMedia?.forPlayer(position: playbackMs, endpoint: next.preview)
      browser?.suspendForPlayer()
      return
    }
    if switching && (listening || following || cloudSession != nil) { cancel() }
    if switching { releasePlaybackDownload() }
    forgetPlaybackPreparation()
    if !next.inlineCaptions { browser?.suspendForPlayer() }
    var item = next
    if let cache = streamCache, !next.keepsPreview(cache.source) { downloads.discardPreview() }
    if next.supportsPreview { prepareStream(&item) }
    playback.select(start: item.position, length: item.duration)
    playbackCaptions.select(sameSeries: item.row.isEpisode && selectedMedia?.row.collectionID == item.row.collectionID)
    autoOffer = []
    previousWebRun = nil
    selectedMedia = item
    subtitles.reset()
    loadSubtitleSnapshot()
  }
  func close() {
    pendingPlayback = nil
    webAudio?.end()
    webAudio = nil
    downloads.discardPreview()
    releasePlaybackDownload()
    forgetPlaybackPreparation()
    autoOffer = []
    if listening || following || cloudSession != nil { cancel() }
    openingCover = nil
    selectedMedia = nil
    subtitles.reset()
    launch { try await self.reload() }
  }
  func finishCaptions() {
    playback.stopFollowing()
    captionTask = CaptionTask()
  }

  func prepareTranslation(_ key: String, session: String) -> (String, Int) {
    let position = key == id ? captionPosition : 0
    return playback.follow(session, at: position)
  }
}
