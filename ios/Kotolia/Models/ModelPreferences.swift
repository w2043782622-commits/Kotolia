import Foundation

/// Keep the installed selection independent from the capabilities people enable.
struct SubtitlePreferences {
  let defaults: UserDefaults

  init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

  var language: String { defaults[.language] }
  var target: String { defaults[.target] }
  var style: String { defaults[.style] }

  func prompt(fallback: String) -> String {
    guard defaults[.promptEnabled] else { return "" }
    return (defaults[.translationPrompt] ?? fallback)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var autoTranslate: Bool {
    defaults[.autoTranslate] && defaults[.subtitleMode] != "original"
  }
  var splitOverlap: Bool { defaults[.splitOverlap] }
  func splitOverlap(resuming version: SubtitleVersion?) -> Bool {
    guard let version, version.resumable else { return splitOverlap }
    return version.watchSplit
  }
  /// Splitting voices turns on once its models are verified, so a paused or failed download leaves it off.
  /// The wish outlives the app, as such a download may be resumed later and from another page.
  func splitOverlapWhenReady() { defaults[.splitOverlapPending] = true }
  func setSplitOverlap(_ enabled: Bool) {
    defaults.remove(.splitOverlapPending)
    defaults[.splitOverlap] = enabled
  }
  func finishSplitOverlap(_ installed: [ModelRecord]) {
    if defaults[.splitOverlapPending], Self.splitsOverlap(installed) { setSplitOverlap(true) }
  }
  static func splitsOverlap(_ models: [ModelRecord]) -> Bool {
    models.contains { ["diarization", "separation"].contains($0.category) }
  }
  var manualMode: Int { splitOverlap ? 2 : 0 }
  var watchMode: Int { manualMode }

  var contextLines: Int {
    min(20, max(0, defaults[.contextLines]))
  }

  // Migrate the active provider once. An old local-only prompt must never
  // silently become part of an existing cloud session.
  func shareTranslationSettings(legacy: CloudOptions?) {
    guard !defaults[.sharedTranslation] else { return }
    if let legacy {
      defaults[.contextLines] = min(20, max(0, legacy.contextLines))
      let custom = !legacy.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      defaults[.promptEnabled] = custom
      if custom {
        if let previous = defaults[.translationPrompt], previous != legacy.prompt {
          defaults[.previousLocalPrompt] = previous
        }
        defaults[.translationPrompt] = legacy.prompt
      }
    }
    defaults[.sharedTranslation] = true
  }

  func reconcile(catalog: [ModelRecord], packs: [Record]) {
    guard !catalog.isEmpty else { return }
    for category in ["vad", "asr", "translation", "diarization", "separation"] {
      if let id = defaults[.model(category)],
         !catalog.contains(where: { $0.identifier == id && $0.category == category }) {
        defaults.remove(.model(category))
      }
    }
    if let pack = defaults[.modelPack],
       !packs.contains(where: { $0.identifier == pack }) {
      defaults.remove(.modelPack)
    }
  }

  func select(_ models: [ModelRecord], pack: String? = nil) {
    if let pack {
      defaults[.modelPack] = pack
    }
    for model in models { defaults[.model(model.category)] = model.identifier }
  }
}

struct SubtitleResources {
  let models: [ModelRecord]
  var missing: [ModelRecord] { models.filter { !$0.ready } }
  var downloadBytes: Int { missing.reduce(0) { $0 + $1.transferBytes } }
  var additionalBytes: Int { missing.reduce(0) { $0 + $1.installationSize } }
  var totalBytes: Int { models.reduce(0) { $0 + $1.installationSize } }

  static func categories(for mode: Int, translate: Bool) -> [String] {
    var categories = ["vad", "asr"]
    if mode > 0 { categories.append("diarization") }
    if mode == 2 { categories.append("separation") }
    if translate { categories.append("translation") }
    return categories
  }
}

extension ModelHost {
  var translationContext: Int { preferences.contextLines }
  var translationTarget: String { preferences.target }
  var translationPrompt: String { preferences.prompt(fallback: state.faithfulPrompt) }
  func modelID(_ category: String) -> String {
    let keys = [
      "asr": "offlineAsrId", "translation": "offlineTranslationId", "vad": "defaultVadId",
      "diarization": "diarizationId", "separation": "separationId",
    ]
    return UserDefaults.standard[.model(category)] ?? state.defaults?.s(
      keys[category] ?? "") ?? ""
  }
  func playbackOverlapMode(_ enabled: Bool) -> Int {
    playbackDuration > 0 && enabled ? 2 : 0
  }
  /// Unfinished subtitles keep the choice they began with, as another one would start a new version
  /// without the lines already heard. The setting applies to the next video or a new version.
  func captionSplit(resuming: Bool = true) -> Bool {
    SubtitlePreferences().splitOverlap(resuming: resuming ? subtitleVersion : nil)
  }
  func activeResources(_ categories: [String]) -> SubtitleResources {
    let ids = Set(categories.map(modelID))
    return SubtitleResources(models: models.filter { ids.contains($0.identifier) })
  }
  var offlineResources: SubtitleResources {
    let mode = SubtitlePreferences().manualMode
    return activeResources(SubtitleResources.categories(for: mode, translate: autoTranslate && !cloudEnabled))
  }
  func playbackRequirements(translate: Bool = false,
                            split: Bool? = nil) -> [ModelRecord] {
    let mode = playbackOverlapMode(split ?? captionSplit())
    return activeResources(SubtitleResources.categories(for: mode, translate: translate && !cloudEnabled)).missing
  }

  func requirements(_ translate: Bool, _ people: Bool, _ separate: Bool = false) -> [ModelRecord] {
    if translate && cloudEnabled { return [] }
    let categories = translate ? ["translation"]
      : SubtitleResources.categories(for: people ? (separate ? 2 : 1) : 0, translate: false)
    return activeResources(categories).missing
  }
}
