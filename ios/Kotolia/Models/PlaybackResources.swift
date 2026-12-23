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
  let start: @MainActor (any CaptionHost) -> Void
  var verified = false

  func matches(media: String, version: SubtitleVersion) -> Bool {
    self.media == media && run == version.run && translation == version.translation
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

extension ModelHost {
  func forgetPlaybackPreparation() {
    if modelManager.preparation != nil { modelManager.preparation = nil }
  }

  var playbackDownload: PackDownload? {
    guard let pending = modelManager.preparation, pending.matches(media: id, version: subtitleVersion),
          let download = packDownload, download.id == pending.plan else { return nil }
    return download
  }
}

extension CaptionHost {
  func inferenceRequirements(_ translate: Bool,
                             intent: TranslationIntent = .pending,
                             split: Bool? = nil, automatic: Bool = false) -> [ModelRecord] {
    let watch = translate && !automatic && intent == .pending && subtitleVersion.resumable
    let split = split ?? captionSplit(resuming: watch)
    let categories = SubtitleResources.inferenceCategories(
      translate: translate, resumeWatch: watch,
      manual: split ? 2 : 0,
      playback: playbackOverlapMode(split),
      automaticTranslation: canAutoTranslate, cloud: cloudEnabled)
    return activeResources(categories).missing
  }

  func preparePlaybackResources(_ missing: [ModelRecord], automatic: Bool,
                                start: @escaping @MainActor (any CaptionHost) -> Void) {
    guard !hasActiveTask, !id.isEmpty, let plan = preparationPlan(missing) else { return }
    modelManager.preparation = PlaybackPreparation(
      media: id, run: subtitleVersion.run, translation: subtitleVersion.translation,
      plan: plan.id, automatic: automatic, start: start)
    resumePlaybackResources()
  }

  func resumePlaybackResources() {
    guard !hasActiveTask, let pending = modelManager.preparation,
          pending.matches(media: id, version: subtitleVersion),
          let plan = setup(pending.plan) else { return }
    let token = pending.token
    useSetup(plan, automatic: pending.automatic) { [weak self] in
      if self?.modelManager.preparation?.token == token {
        self?.modelManager.preparation?.verified = true
      }
    }
  }

  func startPreparedPlayback() {
    guard let pending = modelManager.preparation, pending.verified else { return }
    forgetPlaybackPreparation()
    guard pending.matches(media: id, version: subtitleVersion) else { return }
    guard setup(pending.plan)?.resources.missing.isEmpty == true else {
      note = AppLanguage.text("Check installed models and try again.")
      return
    }
    pending.start(self)
  }
}
