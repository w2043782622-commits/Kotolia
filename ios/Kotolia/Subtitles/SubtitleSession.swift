import Foundation

/// Only content changes publish UI state. Poll tokens never invalidate the view hierarchy.
final class SubtitleReads {
  private(set) var revision = 0
  private var active: UUID?

  @discardableResult
  func invalidate() -> Int {
    active = nil
    revision += 1
    return revision
  }

  func begin(confirmed: Bool) -> UUID? {
    guard confirmed || active == nil else { return nil }
    active = UUID()
    return active
  }

  func accepts(_ token: UUID) -> Bool { active == token }
  func finish(_ token: UUID) { if accepts(token) { active = nil } }
}

struct SubtitleSession {
  let reads = SubtitleReads()
  fileprivate(set) var snapshot = SubtitleSnapshot()
  fileprivate(set) var sourceTracks = [SubtitleTrack]()
  private(set) var pictureTrack = ""
  private(set) var pictureCues = [Record]()
  fileprivate(set) var choosingTrack = false

  mutating func reset() {
    reads.invalidate()
    snapshot = SubtitleSnapshot()
    sourceTracks = []
    choosingTrack = false
    clearPictures()
  }

  mutating func showPictures(_ track: String, _ rows: [Record]) {
    pictureTrack = track
    pictureCues = rows
  }

  mutating func clearPictures() { showPictures("", []) }
}

extension CaptionHost {
  func chooseTrack(_ track: SubtitleTrack) {
    guard let item = selectedMedia, !hasActiveTask else { return }
    let revision = subtitles.reads.invalidate()
    let generation = subtitleVersion.selectionGeneration
    subtitles.choosingTrack = true
    Task {
      defer { if revision == subtitleRevision { subtitles.choosingTrack = false } }
      let result: Record?
      do {
        result = try await SourceTracks.load(item, track: track, generation: generation) {
          revision == self.subtitleRevision
        }
      } catch let error as CoreFailure where error.code == "invalid_version" {
        guard revision == subtitleRevision else { return }
        note = failureMessage(error)
        loadSubtitleSnapshot()
        return
      } catch { result = nil }
      guard revision == subtitleRevision else { return }
      if let rows = result?.list("pictures"), !rows.isEmpty {
        subtitles.showPictures(track.key, rows)
      } else if result?.n("saved") == 1 {
        subtitles.clearPictures()
        loadSubtitleSnapshot(trackChanged: true)
      } else { note = AppLanguage.text("This subtitle track is unavailable.") }
    }
  }
  func loadSubtitleSnapshot(trackChanged: Bool = false) {
    applySubtitle(.load, trackChanged: trackChanged)
  }

  func selectSubtitleVersion(run: String, translation: String? = nil) {
    applySubtitle(.select(run: run, translation: translation))
  }

  func applySubtitle(_ command: SubtitleCommand, trackChanged: Bool = false) {
    let (op, args) = command.request
    if command.intent != .load {
      forgetPlaybackPreparation()
      if cloudSession != nil || (command.intent == .select && following) { cancel() }
    }
    let key = id
    let revision = subtitles.reads.invalidate()
    subtitles.choosingTrack = false
    var request = args
    request["id"] = key
    request["target"] = translationTarget
    if command.intent == .edit {
      let selection = subtitleVersion
      request["run"] = request["run"] ?? selection.run
      request["translation"] = request["translation"] ?? selection.translation
    }
    launch {
      guard revision == self.subtitleRevision else { return }
      if command.intent == .load, !self.subtitleSnapshot.isLoaded, let item = self.selectedMedia,
         let tracks = try? await SourceTracks.discover(item, target: self.translationTarget,
           transfer: self.streamCache ?? self.saving) {
        guard revision == self.subtitleRevision else { return }
        self.subtitles.sourceTracks = tracks
        if !item.hasSubtitleVersions {
          for track in tracks.prefix(8) where !track.picture && !track.forced {
            guard revision == self.subtitleRevision else { return }
            if let result = try? await SourceTracks.load(item, track: track, current: { revision == self.subtitleRevision }),
               result.n("saved") == 1 { break }
          }
        }
      }
      guard revision == self.subtitleRevision else { return }
      let view = try await SubtitleSnapshot.perform(op, request)
      if self.id == key && revision == self.subtitleRevision {
        if command.intent != .load { self.subtitles.clearPictures() }
        self.subtitles.snapshot = view
        switch command {
        case .clearTranslation, .deleteRun, .deleteTranslation:
          self.cloudFailures.mark(0, run: request.s("run"), target: self.translationTarget)
        default: break
        }
        if command.intent == .importText || trackChanged {
          self.playbackCaptions.sourceReady(translate: self.autoTranslate)
          self.followPlayback(key, playing: false)
        }
      }
    }
  }
  /// A confirmed window supersedes an older poll. An unchanged payload can
  /// still confirm a resumed run whose source was already in the cache.
  func refreshSubtitles(_ key: String, confirmed: Bool = false) async throws {
    guard !key.isEmpty, key == id, tasks.ownsSelection(key, subtitleRevision),
          let token = subtitles.reads.begin(confirmed: confirmed) else { return }
    defer { subtitles.reads.finish(token) }
    let next = try await SubtitleSnapshot.poll(key, previous: subtitles.snapshot.reference)
    // An explicit Stop still needs the last committed rows and their undo flags.
    if !confirmed { try Task.checkCancellation() }
    guard subtitles.reads.accepts(token), key == id else { return }
    if let next { subtitles.snapshot = next }
    if next != nil || confirmed { cloudSession?.observe(subtitleSnapshot, confirmed: confirmed) }
  }
}
