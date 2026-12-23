import Foundation

enum TranslationIntent: Equatable {
  case pending
  case line(Int, instructions: String)
  case all(preserveEdits: Bool)

  func options(defaultPrompt: String) -> Record {
    var args: Record = ["foreignOnly": self == .pending, "translationPrompt": defaultPrompt]
    switch self {
    case .pending: args["mode"] = "continue"
    case .line(let cue, let instructions):
      args["mode"] = "line"
      args["cue"] = cue
      let prompt = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
      if !prompt.isEmpty { args["translationPrompt"] = prompt }
    case .all(let keep):
      args["mode"] = "all"
      args["preserveEdits"] = keep
    }
    return args
  }
}

extension CaptionHost {
  var supportsCaptionPipeline: Bool {
    ProcessInfo.processInfo.activeProcessorCount >= 4 && !ProcessInfo.processInfo.isLowPowerModeEnabled
  }

  func infer(_ translate: Bool, _ language: String, _ style: String,
             automatic: Bool = false, intent: TranslationIntent = .pending,
             split: Bool? = nil) {
    guard !hasActiveTask else { return }
    let split = split ?? captionSplit(resuming: translate && !automatic && intent == .pending)
    let local = selectedMedia?.stream != true
    let original = selectedMedia?.original
    let windowed = local && (1...86_400_000).contains(playbackDuration) && autoTranslate
    let missing = inferenceRequirements(translate, intent: intent, split: split, automatic: automatic)
    if !missing.isEmpty {
      preparePlaybackResources(missing, automatic: automatic) { store in
        store.infer(translate, language, style, automatic: automatic, intent: intent, split: split)
      }
      return
    }
    let resumeWatch = translate && !automatic && intent == .pending && subtitleVersion.resumable
    if (!translate && (windowed || !local)) || resumeWatch {
      let start = CaptionStart(position: playbackMs, bilingual: translate || canAutoTranslate,
                               local: local, automatic: automatic)
      listen(start, options: RecognitionOptions(language: translate ? nil : language, style: style,
                                                split: split, fresh: !translate && !subtitleVersion.run.isEmpty))
      return
    }
    if translate && cloudEnabled {
      translateCloud(style, intent: intent, automatic: automatic)
      return
    }
    beginCaptions(translate ? .translate : .recognize, follow: automatic)
    let selectedVersion = subtitleVersion.translation
    let key = id
    let run = subtitleVersion.run
    let model = modelID(translate ? "translation" : "asr")
    let vad = modelID("vad")
    let options = intent.options(defaultPrompt: translationPrompt)
    let backend = TranslationBackend.current
    perform(.inference, AppLanguage.text("Preparing subtitles…"), translating: translate) {
      try Task.checkCancellation()
      self.captionTask.input = .inference
      self.taskLabel = translate ? AppLanguage.text("Translating…") : AppLanguage.text("Transcribing…")
      self.progress = 0
      if translate {
        let (session, priority) = self.prepareTranslation(key)
        let result = try await Core.call(
          "translate",
          [
            "session": session, "position": priority,
            "contextLines": self.translationContext,
            "id": key, "model": model, "run": run, "style": style, "seed": selectedVersion,
            "translation": selectedVersion,
            "translationBackend": backend.rawValue,
            "target": self.translationTarget,
          ].merging(options) { _, value in value })
        if self.captionActive && result.n("unchanged") == 1 {
          self.note = AppLanguage.text("Translation unchanged")
        }
      } else {
        _ = try await Core.call(
          "asr", ["id": key, "edition": UUID().uuidString, "model": model, "vad": vad, "overlapOnly": split, "language": language,
                  "pipeline": split && self.supportsCaptionPipeline],
          original: original)
      }
    }
  }
}
