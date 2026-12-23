import Foundation

enum CaptionScheduling {
  // Delayed player samples at up to 3x are still continuous playback.
  static func isSeek(from: Int, to: Int, elapsedMs: Int) -> Bool {
    to >= 0 && (from - to > 900 || to - from > max(2000, elapsedMs * 3 + 500))
  }
}

enum PlaybackAction { case watch, translate }

final class PlaybackCaptions {
  private var autoPending = false
  private var playbackStarted = false
  private(set) var afterSource = false
  var declinedOffer = false

  // Partial timelines can have text to translate without permission to resume recognition.
  static func openingTask(webLive: Bool, webRequest: Bool, action: SuggestedAction, translate: Bool) -> PlaybackAction? {
    if webLive || (webRequest && action == .watch) { return .watch }
    return translate ? .translate : nil
  }

  func select(sameSeries: Bool) {
    playbackStarted = false
    afterSource = false
    if !sameSeries { declinedOffer = false }
    autoPending = true
  }

  func retry() { autoPending = true }
  func stop() { autoPending = false }

  func sourceReady(translate: Bool) {
    afterSource = true
    autoPending = translate
  }

  func afterRecognition(translate: Bool, live: Bool) {
    afterSource = translate
    autoPending = translate && !live
  }

  // Playback can start before models or the selected timeline are ready.
  func consume(playing: Bool, ready: Bool) -> Bool {
    if playing { playbackStarted = true }
    guard playbackStarted || afterSource, autoPending, ready else { return false }
    autoPending = false
    return true
  }
}

extension CaptionHost {
  private var playbackTask: PlaybackAction? {
    PlaybackCaptions.openingTask(webLive: webLive, webRequest: !webCaptionSource.isEmpty,
      action: subtitleVersion.playbackAction, translate: subtitleVersion.pendingTranslation && canAutoTranslate)
  }

  func followPlayback(_ mediaID: String, playing: Bool) {
    guard selectedMedia?.isWaitingForCache == false, id == mediaID, playbackDuration > 0 || webLive else { return }
    let ready = !taskRunning && subtitleSnapshot.isLoaded && !models.isEmpty
    guard playbackCaptions.consume(playing: playing, ready: ready) else { return }
    guard let action = playbackTask, action == .translate || !playbackCaptions.afterSource else { return }
    let missing = action == .watch ? playbackRequirements(translate: canAutoTranslate) : requirements(true, false)
    if missing.isEmpty { startPlaybackTask() }
    else if !playbackCaptions.declinedOffer { autoOffer = missing }
  }

  func resolveOffer(_ accept: Bool) {
    let missing = autoOffer
    autoOffer = []
    guard !missing.isEmpty else { return }
    if accept {
      preparePlaybackResources(missing, automatic: true) { store in
        store.playbackCaptions.retry()
        store.followPlayback(store.id, playing: false)
      }
    } else {
      if !webCaptionSource.isEmpty && (webLive || timeline.rows.isEmpty) { close(); return }
      playbackCaptions.declinedOffer = true
      // Existing on-device recognition remains usable after declining a translation download.
      if playbackTask == .watch, playbackRequirements().isEmpty {
        startPlaybackTask(originalOnly: true)
      }
    }
  }

  private func startPlaybackTask(originalOnly: Bool = false) {
    guard !taskRunning, let item = selectedMedia else { return }
    let prefs = UserDefaults.standard
    let style = subtitleVersion.selectedStyle ?? prefs[.style]
    if webLive { previousWebRun = subtitleVersion.run }
    switch playbackTask {
    case .watch:
      let start = CaptionStart(position: playbackMs, bilingual: canAutoTranslate && !originalOnly,
                               local: !item.stream, automatic: !webLive)
      listen(start, options: RecognitionOptions(style: style))
    case .translate:
      infer(true, prefs[.language], style, automatic: true)
    case nil: break
    }
  }
}
