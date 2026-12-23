import Foundation

/// The action belongs to this playback selection. Only the model IDs and
/// download checkpoint may persist. Instructions and media IDs stay in memory.
struct PlaybackPreparation {
  let token = UUID()
  let media: String
  let run: String
  let translation: String
  let plan: String
  let automatic: Bool
  let start: @MainActor (LibraryStore) -> Void
  var verified = false

  func matches(media: String, studio: Record) -> Bool {
    self.media == media && run == studio.s("run") && translation == studio.s("translation")
  }
}

extension SubtitleResources {
  static func inferenceCategories(translate: Bool, resumeWatch: Bool, manual: Int, playback: Int,
                                  automaticTranslation: Bool, cloud: Bool) -> [String] {
    if translate && !resumeWatch { return cloud ? [] : ["translation"] }
    return categories(for: resumeWatch ? playback : manual,
                      translate: !cloud && (translate || automaticTranslation))
  }
}

extension LibraryStore {
  var playbackDownload: PackDownload? {
    guard let pending = playbackPreparation, pending.matches(media: id, studio: studio),
          let download = packDownload, download.id == pending.plan else { return nil }
    return download
  }

  func inferenceRequirements(_ translate: Bool,
                             intent: TranslationIntent = .pending,
                             split: Bool? = nil, automatic: Bool = false) -> [Record] {
    let watch = translate && !automatic && intent == .pending && studio.n("watch") == 1
    let split = split ?? captionSplit(resuming: watch)
    let categories = SubtitleResources.inferenceCategories(
      translate: translate, resumeWatch: watch,
      manual: split ? 2 : 0,
      playback: playbackOverlapMode(split),
      automaticTranslation: canAutoTranslate, cloud: cloudEnabled)
    return activeResources(categories).missing
  }

  func preparePlaybackResources(_ missing: [Record], automatic: Bool,
                                start: @escaping @MainActor (LibraryStore) -> Void) {
    guard !hasActiveTask, !id.isEmpty, let plan = preparationPlan(missing) else { return }
    playbackPreparation = PlaybackPreparation(
      media: id, run: studio.s("run"), translation: studio.s("translation"),
      plan: plan.id, automatic: automatic, start: start)
    resumePlaybackResources()
  }

  func resumePlaybackResources() {
    guard !hasActiveTask, let pending = playbackPreparation,
          pending.matches(media: id, studio: studio),
          let plan = setup(pending.plan) else { return }
    let token = pending.token
    useSetup(plan, automatic: pending.automatic) { [weak self] in
      if self?.playbackPreparation?.token == token {
        self?.playbackPreparation?.verified = true
      }
    }
  }

  func startPreparedPlayback() {
    guard let pending = playbackPreparation, pending.verified else { return }
    playbackPreparation = nil
    guard pending.matches(media: id, studio: studio) else { return }
    guard setup(pending.plan)?.resources.missing.isEmpty == true else {
      note = AppLanguage.text("Check installed models and try again.")
      return
    }
    pending.start(self)
  }
}
