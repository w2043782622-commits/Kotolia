import Foundation

extension CaptionHost {
  func perform(_ kind: LibraryTask, _ label: String, translating: Bool,
               _ work: @escaping () async throws -> Void) {
    guard let run = tasks.begin(kind, media: id, revision: subtitleRevision, label: label) else {
      note = AppLanguage.text("Wait for the current task to finish.")
      return
    }
    run.worker = Task {
      Diagnostics.event("task.started")
      let poll = Task {
        try await pollCaptionTask(translating: translating)
      }
      let outcome: TaskOutcome
      do {
        tasks.started(run)
        try await work()
        await cloudSession?.finish()
        if Task.isCancelled || cloudSession?.cancelled == true {
          outcome = .cancelled
        } else {
          outcome = cloudSession?.failed == true ? .failed(code: nil) : .succeeded
        }
        switch outcome {
        case .succeeded: Diagnostics.event("task.completed")
        case .cancelled: Diagnostics.event("task.cancelled")
        case .failed: Diagnostics.event("task.failed")
        }
      } catch {
        cloudSession?.cancel()
        await cloudSession?.finish()
        outcome = Task.isCancelled ? .cancelled : .failed(code: (error as? CoreFailure)?.code)
        Diagnostics.event(Task.isCancelled ? "task.cancelled" : "task.failed", code: (error as NSError).code)
        if !Task.isCancelled && (!run.captions || run.matches(id, subtitleRevision)) {
          note = failureMessage(error)
        }
      }
      tasks.finishing(run, outcome)
      poll.cancel()
      _ = await poll.result
      await run.cancellation?.value
      finishCaptions()
      try? await reload()
      if run.matches(id, subtitleRevision) {
        try? await refreshSubtitles(run.media, confirmed: true)
      }
      tasks.release(run)
      startPreparedPlayback()
    }
  }

  func cancel() {
    guard let run = tasks.stop() else { return }
    playbackCaptions.stop()
    cloudSession?.cancel()
    captionTask.attempt?.stop()
    run.worker?.cancel()
    // Keep ownership until the unscoped core cancellation has returned.
    if run.usesCore && cloudSession?.watch != false {
      run.cancellation = Task { _ = try? await Core.call("cancel") }
    }
  }
}
