import Foundation

enum CaptionScheduling {
  // Delayed player samples at up to 3x are still continuous playback.
  static func isSeek(from: Int, to: Int, elapsedMs: Int) -> Bool {
    to >= 0 && (from - to > 900 || to - from > max(2000, elapsedMs * 3 + 500))
  }

  static func next(_ pending: [Record], at position: Int) -> Int {
    pending.firstIndex { $0.n("end") > position } ?? 0
  }
}

final class PlaybackCaptions {
  private var autoPending = false
  private var playbackStarted = false
  private(set) var afterSource = false
  var declinedOffer = false

  // Partial timelines can have text to translate without permission to resume recognition.
  static func openingTask(webLive: Bool, webRequest: Bool, action: String, translate: Bool) -> String? {
    if webLive || (webRequest && action == "watch") { return "watch" }
    return translate ? "translate" : nil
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

extension LibraryStore {
  private var playbackTask: String? {
    PlaybackCaptions.openingTask(webLive: webLive, webRequest: !webCaptionSource.isEmpty,
      action: studio.s("playbackAction"), translate: studio.n("watch") == 0 && studio.n("translationPaused") == 0 &&
        studio.n("needsTranslation") == 1 && canAutoTranslate)
  }

  func followPlayback(_ mediaID: String, playing: Bool) {
    guard selected?.s("waitingForCache").isEmpty == true, id == mediaID, playbackDuration > 0 || webLive else { return }
    let ready = !taskRunning && studio["rows"] != nil && !models.isEmpty
    guard playbackCaptions.consume(playing: playing, ready: ready) else { return }
    guard let action = playbackTask, action == "translate" || !playbackCaptions.afterSource else { return }
    let missing = action == "watch" ? playbackRequirements(translate: canAutoTranslate) : requirements(true, false)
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
      if playbackTask == "watch", playbackRequirements().isEmpty {
        startPlaybackTask(originalOnly: true)
      }
    }
  }

  private func startPlaybackTask(originalOnly: Bool = false) {
    guard !taskRunning, let item = selected else { return }
    let prefs = UserDefaults.standard
    let version = studio.list("versions").first { $0.identifier == studio.s("translation") }
    let style = version?.s("prompt_style") ?? prefs.string(forKey: "style") ?? "natural"
    if webLive { previousWebRun = studio.s("run") }
    switch playbackTask {
    case "watch":
      listen(playbackMs, canAutoTranslate && !originalOnly, [],
             local: item.s("kind") != "online_stream", automatic: !webLive, foreignOnly: true, requestedStyle: style)
    case "translate":
      infer(true, prefs.string(forKey: "language") ?? "auto", style, automatic: true)
    default: break
    }
  }
}
