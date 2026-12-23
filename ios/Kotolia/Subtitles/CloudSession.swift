import Foundation

/// Failed sessions are retried only by an explicit action, including after an
/// app restart. Store counts against opaque run IDs, never text or credentials.
struct CloudFailures {
  private struct Failure: Codable {
    let run: String
    let target: String
    let translation: String?
    let count: Int
  }

  private let defaults: UserDefaults
  private static let key = "pendingCloudRetries"
  private var entries: [Failure]

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    entries = (try? JSONDecoder().decode([Failure].self, from: defaults.data(forKey: Self.key) ?? Data())) ?? []
  }

  func count(run: String, target: String) -> Int {
    entries.first { $0.run == run && $0.target == target }?.count ?? 0
  }

  func visibleCount(studio: Record, target: String) -> Int {
    guard let failure = entries.first(where: { $0.run == studio.s("run") && $0.target == target }),
          failure.translation == nil || failure.translation == studio.s("translation") else { return 0 }
    return min(failure.count, max(0, studio.n("required") - studio.n("translated")))
  }

  mutating func mark(_ count: Int, run: String, target: String, translation: String? = nil) {
    guard !run.isEmpty else { return }
    if count == 0 && self.count(run: run, target: target) == 0 { return }
    entries.removeAll { $0.run == run && $0.target == target }
    if count > 0 {
      entries.append(Failure(run: run, target: target, translation: translation, count: count))
    }
    defaults.set(try? JSONEncoder().encode(entries), forKey: Self.key)
  }
}

/// One active plan per run. While the network is busy, coalesce newly committed
/// ASR windows into a single later plan. Never send a failed cue again on a poll.
@MainActor
final class CloudSession {
  private struct Superseded: Error {}
  private struct Snapshot {
    let run: String
    let translation: String
    let selectionGeneration: Int
    let outstanding: Int
  }
  private weak var store: LibraryStore?
  let mediaID: String
  private let inputRun: String
  private let inputCount: Int
  private let style: String
  private let target: String
  private let intent: TranslationIntent
  private let instructions: String
  private let contextLines: Int
  let watch: Bool
  private(set) var failed = false
  private(set) var cancelled = false
  private let automatic: Bool
  private var client: CloudClient?
  private var currentRun: String?
  private var observed = 0
  private var attempted = Set<Int>()
  private var remaining = 0
  private var activeTranslation = ""
  private var generation: Int?
  private var replies = [Int: String]()
  private var next: Snapshot?
  private var accepting = true
  private var worker: Task<Void, Never>?

  init(store: LibraryStore, style: String, intent: TranslationIntent = .pending,
       watch: Bool, automatic: Bool) {
    self.store = store
    mediaID = store.id
    inputRun = store.studio.s("run")
    inputCount = store.studio.list("rows").count
    self.style = style
    target = store.translationTarget
    self.intent = intent
    instructions = store.translationPrompt
    contextLines = store.translationContext
    self.watch = watch
    self.automatic = automatic
  }

  func observe(_ studio: Record, confirmed: Bool = false) {
    guard accepting, let store, store.cloudEnabled, store.id == mediaID else { return }
    let run = studio.s("run")
    let count = studio.list("rows").count
    guard !run.isEmpty, count > 0 else { return }
    if let currentRun, currentRun != run {
      // A slow poll can complete just after a newer window confirms its run.
      // Explicit version changes are cancelled by the store before switching.
      if confirmed { cancel() }
      return
    }
    if !confirmed {
      // A previous selection may still be visible while the first new source
      // window loads. Newly committed lines also confirm a resumed run.
      guard watch, currentRun != nil || run != inputRun || count > inputCount else { return }
    }
    guard count > observed else { return }
    if automatic && (studio.n("translationPaused") == 1 || store.cloudFailures.count(run: run, target: target) > 0) {
      cancel()
      return
    }
    guard generation == nil || generation == studio.n("selectionGeneration") else {
      cancel()
      return
    }
    generation = studio.n("selectionGeneration")
    currentRun = run
    observed = count
    next = Snapshot(run: run, translation: studio.s("translation"),
                    selectionGeneration: studio.n("selectionGeneration"),
                    outstanding: max(0, studio.n("required") - studio.n("translated")))
    if worker == nil {
      worker = Task { await self.drain() }
    }
  }

  func finish() async {
    accepting = false
    if watch, !cancelled, worker != nil, let store, store.id == mediaID {
      store.captionProgress.finishSource()
      store.progress = 0
    }
    await worker?.value
  }

  func cancel() {
    cancelled = true
    accepting = false
    next = nil
    worker?.cancel()
  }

  private func drain() async {
    defer { worker = nil }
    while let snapshot = next, !Task.isCancelled {
      next = nil
      remaining = snapshot.outstanding
      activeTranslation = snapshot.translation
      do {
        if client == nil { client = try await CloudClient(credentials: CloudVault.shared.active()) }
        guard let client else { throw CloudIssue.credential }
        var plan = snapshot
        var retries = 0
        while true {
          do {
            try await translate(plan, with: client)
            break
          } catch is Superseded {
            try Task.checkCancellation()
            guard intent == .pending, let store, store.id == mediaID, store.cloudSession === self
            else { throw CancellationError() }
            let view = try await Core.call("studio", ["id": mediaID, "target": target])
            guard view.s("run") == snapshot.run, view.n("selectionGeneration") == snapshot.selectionGeneration,
                  view.n("translationPaused") == 0, view.s("translation") == activeTranslation
            else { throw CancellationError() }
            guard retries < 2 else { throw CloudIssue.unavailable }
            retries += 1
            plan = Snapshot(run: snapshot.run, translation: activeTranslation,
                            selectionGeneration: snapshot.selectionGeneration,
                            outstanding: max(0, view.n("required") - view.n("translated")))
            try await Task.sleep(for: .milliseconds(150 * retries))
          }
        }
      } catch is CancellationError {
        cancelled = true
        accepting = false
        return
      } catch {
        guard !Task.isCancelled, let store, store.id == mediaID, store.cloudSession === self else { return }
        failed = true
        accepting = false
        next = nil
        let issue = (error as? CloudIssue) ?? .unsupported
        store.note = issue.localizedDescription
        if case .line = intent { return }
        store.cloudFailures.mark(max(1, remaining), run: snapshot.run, target: target,
                                 translation: activeTranslation)
        return
      }
    }
  }

  private func translate(_ snapshot: Snapshot, with client: CloudClient) async throws {
    guard let store, store.id == mediaID, store.cloudEnabled, store.cloudSession === self, store.translationTarget == target
    else { throw CancellationError() }
    try Task.checkCancellation()
    let profile = client.configuration
    let options = intent.options(defaultPrompt: instructions)
    let args: Record = [
      "id": mediaID, "run": snapshot.run, "translation": snapshot.translation,
      "selectionGeneration": snapshot.selectionGeneration,
      "style": style, "target": target, "model": profile.profile.modelID,
      "revision": profile.revision, "contextLines": contextLines,
      "deepseek": profile.profile.provider == .deepseek,
    ]
    let plan: Record
    do { plan = try await Core.call("cloudPlan", args.merging(options) { _, value in value }) }
    catch let failure as CoreFailure where failure.code == "stale_translation" { throw Superseded() }
    activeTranslation = plan.s("translation")
    let signature: Record = [
      "id": mediaID, "run": snapshot.run,
      "translation": plan.s("translation"), "session": plan.s("session"),
    ]
    do {
      try Task.checkCancellation()
      var rejected = false
      let cues = plan.list("items").map(CloudCue.init).filter { !attempted.contains($0.id) || replies[$0.id] != nil }
      remaining = cues.count
      if !watch { store.captionProgress.phase = "translate" }
      store.captionProgress.required = plan.n("required")
      store.captionProgress.translated = plan.n("translated")
      let prompt = options.s("translationPrompt")
      try await CloudDispatcher.dispatch(cues, concurrency: profile.options.concurrency,
        savedReplies: replies, shouldReplan: { _ in rejected || self.next != nil },
        didIssue: { self.attempted.insert($0) },
        position: { store.captionPosition }
      ) { [style, target] cue in
        try await client.translate(text: cue.text, previous: cue.previous,
                                   prompt: prompt, style: style, target: target)
      } commit: { cue, text in
        try Task.checkCancellation()
        guard store.cloudEnabled, store.id == self.mediaID, store.cloudSession === self, store.translationTarget == self.target
        else { throw CancellationError() }
        var write = signature
        write["cue"] = cue
        write["text"] = text
        let result = try await Core.call("cloudWrite", write)
        try Task.checkCancellation()
        guard store.id == self.mediaID, store.cloudSession === self else { throw CancellationError() }
        guard result.n("accepted") == 1 else {
          // Let billed siblings settle. Only replay replies still missing from the next plan.
          self.replies[cue] = text
          rejected = true
          return
        }
        self.replies.removeValue(forKey: cue)
        self.remaining -= 1
        store.captionProgress.translated += 1
        if result.n("unchanged") == 1 { store.note = AppLanguage.text("Translation unchanged") }
      }
      if rejected { throw Superseded() }
    } catch {
      _ = try? await Core.call("cloudFinish", signature)
      throw error
    }
    let finished = try await Core.call("cloudFinish", signature)
    try Task.checkCancellation()
    guard store.id == mediaID, store.cloudSession === self else { throw CancellationError() }
    guard finished.n("accepted") == 1 else { throw Superseded() }
    if case .line = intent { return }
    store.cloudFailures.mark(0, run: snapshot.run, target: target)
  }
}

extension LibraryStore {
  var translationTarget: String { UserDefaults.standard.string(forKey: "target") ?? "zh-CN" }
  var cloudRetryCount: Int {
    cloudEnabled ? cloudFailures.visibleCount(studio: studio, target: translationTarget) : 0
  }

  func translateCloud(_ style: String, intent: TranslationIntent, automatic: Bool) {
    guard !hasActiveTask, cloudEnabled, !studio.s("run").isEmpty else { return }
    beginCaptions(true, follow: true)
    let session = CloudSession(store: self, style: style, intent: intent, watch: false, automatic: automatic)
    cloudSession = session
    perform(AppLanguage.text("Translating…")) {
      try Task.checkCancellation()
      self.markInference(session.mediaID)
      session.observe(self.studio, confirmed: true)
    }
  }

  func translateRegenerated(_ key: String, _ style: String, _ result: Record) async throws {
    for entry in result.list("regenerated") {
      try Task.checkCancellation()
      try await refreshSubtitles(key, confirmed: true)
      guard cloudEnabled, id == key, studio.s("run") == result.s("run") else { return }
      let session = CloudSession(store: self, style: style,
                                 intent: .line(entry.n("id"), instructions: ""), watch: false, automatic: false)
      cloudSession = session
      session.observe(studio, confirmed: true)
      await session.finish()
      if session.cancelled || session.failed { return }
    }
  }

  func confirmCloudWindow(_ id: String) async {
    guard cloudSession?.mediaID == id, !Task.isCancelled else { return }
    try? await refreshSubtitles(id, confirmed: true)
  }
}
