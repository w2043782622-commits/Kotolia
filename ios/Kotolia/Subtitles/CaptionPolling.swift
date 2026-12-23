import Foundation

/// A task may still publish source rows while translation warms up.
struct CaptionPollPolicy {
  private var waiting: Bool
  private var checks = 0
  private var cloudCount: Int?

  init(translating: Bool) { waiting = translating }
  var delayMs: Int { waiting ? 60 : 500 }

  mutating func shouldRead(listening: Bool, inferring: Bool, firstTranslation: Bool) -> Bool {
    guard waiting && (inferring || listening) else { return true }
    waiting = !firstTranslation
    checks += 1
    return !waiting || (listening && checks % 8 == 0)
  }

  mutating func changed(_ translated: Int?) -> Bool {
    if let translated, translated == cloudCount { return false }
    cloudCount = translated
    return true
  }
}

extension CaptionHost {
  func pollCaptionTask(translating: Bool) async throws {
    var policy = CaptionPollPolicy(translating: translating)
    while !Task.isCancelled {
      try await Task.sleep(for: .milliseconds(policy.delayMs))
      let attempt = captionTask.attempt
      let result = try await Core.call("status")
      try Task.checkCancellation()
      guard attempt === captionTask.attempt, attempt?.interrupted != true else { continue }
      if captionActive {
        var next = captionProgress
        next.observe(result)
        if next != captionProgress { captionProgress = next }
        let end = result.n("readyWindowEnd")
        if end > 0 && result.n("running") == 1 { attempt?.confirm(end) }
      }
      guard policy.shouldRead(listening: listening, inferring: inferring,
                              firstTranslation: result.n("firstTranslation") != 0) else { continue }
      if captionActive {
        // Network-only jobs cannot change rows until a write is accepted.
        let cloudCount = !listening && cloudSession != nil ? captionProgress.translated : nil
        if policy.changed(cloudCount) {
          try await refreshSubtitles(id)
        }
      }
      if result.n("running") == 1 { progress = Double(result.n("percent")) / 100 }
    }
  }
}
