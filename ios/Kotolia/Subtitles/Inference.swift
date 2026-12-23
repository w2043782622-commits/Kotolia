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

extension LibraryStore {
  var supportsCaptionPipeline: Bool {
    ProcessInfo.processInfo.activeProcessorCount >= 4 && !ProcessInfo.processInfo.isLowPowerModeEnabled
  }

  func infer(_ translate: Bool, _ language: String, _ style: String,
             automatic: Bool = false, intent: TranslationIntent = .pending,
             split: Bool? = nil) {
    guard !hasActiveTask else { return }
    let split = split ?? captionSplit(resuming: translate && !automatic && intent == .pending)
    let local = selected?.s("kind") != "online_stream"
    let original = selected?["original"] as? OriginalVideo
    let windowed = local && (1...86_400_000).contains(playbackDuration) && autoTranslate
    let missing = inferenceRequirements(translate, intent: intent, split: split, automatic: automatic)
    if !missing.isEmpty {
      preparePlaybackResources(missing, automatic: automatic) { store in
        store.infer(translate, language, style, automatic: automatic, intent: intent, split: split)
      }
      return
    }
    let resumeWatch = translate && !automatic && intent == .pending && studio.n("watch") == 1
    if (!translate && (windowed || !local)) || resumeWatch {
      listen(playbackMs, translate || canAutoTranslate, [], local: local, automatic: automatic,
             foreignOnly: true, inputLanguage: translate ? nil : language, requestedStyle: style, split: split,
             fresh: !translate && !studio.s("run").isEmpty)
      return
    }
    if translate && cloudEnabled {
      translateCloud(style, intent: intent, automatic: automatic)
      return
    }
    beginCaptions(translate, follow: automatic, generate: !translate)
    let selectedVersion = studio.s("translation")
    let key = id
    let run = studio.s("run")
    let model = modelID(translate ? "translation" : "asr")
    let vad = modelID("vad")
    let options = intent.options(defaultPrompt: translationPrompt)
    let backend = TranslationBackend.current
    perform(AppLanguage.text("Preparing subtitles…"), translating: translate) {
      try Task.checkCancellation()
      self.markInference(key)
      self.busy = translate ? AppLanguage.text("Translating…") : AppLanguage.text("Transcribing…")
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
            "target": UserDefaults.standard.string(forKey: "target") ?? "zh-CN",
          ].merging(options) { _, value in value })
        if key == self.id && result.n("unchanged") == 1 {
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
