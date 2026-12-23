import Foundation

extension CaptionHost {
  func listen(_ start: CaptionStart, missing: [ModelRecord] = [], options: RecognitionOptions = .init()) {
    guard !taskRunning, let media = selectedMedia else { return }
    let split = options.split ?? captionSplit(resuming: !options.fresh)
    if !missing.isEmpty {
      preparePlaybackResources(missing, automatic: start.automatic) { store in
        // Resume at the current clock, keeping the overlap choice made before installation.
        var resumed = start
        resumed.position = store.playbackMs
        var settings = options
        settings.split = split
        store.listen(resumed, options: settings)
      }
      return
    }
    let local = start.local
    let automatic = start.automatic
    let cue = start.cue
    beginCaptions(start.operation, follow: true)
    let capture = media.browserMedia && webLive ? webAudio : nil
    let key = media.id
    let job = CaptionJob(start: start, options: options, version: subtitleVersion, cloudEnabled: cloudEnabled,
                         overlap: playbackOverlapMode(split) == 2, model: modelID("asr"), vad: modelID("vad"),
                         llm: modelID("translation"), backend: TranslationBackend.current.rawValue, prompt: translationPrompt)
    perform(.watch, AppLanguage.text("Preparing subtitles…"), translating: job.localTranslation) { [self] in
      guard key == id else { return }
      while !local && selectedMedia?.isWaitingForCache == true {
        try await Task.sleep(for: .milliseconds(60))
      }
      let source = try CaptionSource(access: self, media: media, local: local, position: start.position, capture: capture)
      defer { source.close() }
      let prepared = try await source.prepare(job.resumeRun)
      try Task.checkCancellation()
      guard id == key, !automatic || prepared.supportsAutomatic else { return }
      captionTask.input = .listening
      taskLabel = local ? AppLanguage.text("Generating bilingual subtitles…") : AppLanguage.text("Transcribing online audio…")
      let plan = prepared.plan
      let recognized = plan.recognized(job.prior)
      captionProgress = CaptionProgress(
        phase: "recognize", coverage: plan.windows.isEmpty ? nil : plan.coverage(recognized),
        streaming: true, before: job.prior.isEmpty && cue == nil ? subtitleVersion.run : "")
      let style = options.style ?? preferences.style
      if job.cloud && cloudEnabled && cue == nil {
        cloudSession = CloudSession(store: self, style: style, watch: true, automatic: automatic || options.language != nil)
      }
      let request = job.request(key, prepared, defaultLanguage: preferences.language, style: style,
                                target: translationTarget, context: translationContext, pipeline: supportsCaptionPipeline)
      let worker = CaptionWorker(runtime: self, source: source, prepared: prepared, request: request)
      if let cue {
        guard !prepared.live, let window = cue.window(in: plan.windows.map(\.row)) else {
          throw Problem(AppLanguage.text("Download this video to regenerate a line."))
        }
        captionProgress.coverage = nil
        let result = try await worker.process(window)
        if job.cloud { try await translateRegenerated(key, style, result.row) }
        return
      }
      if plan.windows.isEmpty {
        _ = try await worker.process(prepared.first)
        await confirmCloudWindow(key)
      } else {
        try await worker.generate(recognized: recognized)
      }
      try await refreshSubtitles(key, confirmed: true)
      if captionActive, subtitleSnapshot.heardNothing { note = CoreFailure.label("No speech detected") }
    }
  }
}
