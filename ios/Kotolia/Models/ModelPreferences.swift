import Foundation

/// Keep the installed selection independent from the capabilities people enable.
struct SubtitlePreferences {
  let defaults: UserDefaults

  init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

  var autoTranslate: Bool {
    (defaults.object(forKey: "autoTranslate") == nil || defaults.bool(forKey: "autoTranslate"))
      && defaults.string(forKey: "subtitleMode") != "original"
  }
  var splitOverlap: Bool { defaults.object(forKey: "splitOverlappingSpeech") as? Bool ?? false }
  func splitOverlap(resuming studio: Record) -> Bool {
    studio.n("watch") == 1 ? studio.n("watchSplit") == 1 : splitOverlap
  }
  /// Splitting voices turns on once its models are verified, so a paused or failed download leaves it off.
  /// The wish outlives the app, as such a download may be resumed later and from another page.
  func splitOverlapWhenReady() { defaults.set(true, forKey: "splitOverlapPending") }
  func setSplitOverlap(_ enabled: Bool) {
    defaults.removeObject(forKey: "splitOverlapPending")
    defaults.set(enabled, forKey: "splitOverlappingSpeech")
  }
  func finishSplitOverlap(_ installed: [Record]) {
    if defaults.bool(forKey: "splitOverlapPending"), Self.splitsOverlap(installed) { setSplitOverlap(true) }
  }
  static func splitsOverlap(_ models: [Record]) -> Bool {
    models.contains { ["diarization", "separation"].contains($0.s("category")) }
  }
  var manualMode: Int { splitOverlap ? 2 : 0 }
  var watchMode: Int { manualMode }

  var contextLines: Int {
    min(20, max(0, defaults.object(forKey: "contextLines") as? Int ?? 10))
  }

  // Migrate the active provider once. An old local-only prompt must never
  // silently become part of an existing cloud session.
  func shareTranslationSettings(legacy: CloudOptions?) {
    guard !defaults.bool(forKey: "sharedTranslationV1") else { return }
    if let legacy {
      defaults.set(min(20, max(0, legacy.contextLines)), forKey: "contextLines")
      let custom = !legacy.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      defaults.set(custom, forKey: "promptEnabled")
      if custom {
        if let previous = defaults.string(forKey: "translationPrompt"), previous != legacy.prompt {
          defaults.set(previous, forKey: "previousLocalPrompt")
        }
        defaults.set(legacy.prompt, forKey: "translationPrompt")
      }
    }
    defaults.set(true, forKey: "sharedTranslationV1")
  }

  func reconcile(catalog: [Record], packs: [Record]) {
    guard !catalog.isEmpty else { return }
    for category in ["vad", "asr", "translation", "diarization", "separation"] {
      if let id = defaults.string(forKey: category),
         !catalog.contains(where: { $0.identifier == id && $0.s("category") == category }) {
        defaults.removeObject(forKey: category)
      }
    }
    if let pack = defaults.string(forKey: "modelPack"),
       !packs.contains(where: { $0.identifier == pack }) {
      defaults.removeObject(forKey: "modelPack")
    }
  }

  func select(_ models: [Record], pack: String? = nil) {
    if let pack {
      defaults.set(pack, forKey: "modelPack")
    }
    for model in models { defaults.set(model.identifier, forKey: model.s("category")) }
  }
}

struct SubtitleResources {
  let models: [Record]
  var missing: [Record] { models.filter { $0.n("ready") == 0 } }
  var downloadBytes: Int { missing.reduce(0) { $0 + $1.n("size") } }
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

extension Dictionary where Key == String, Value == Any {
  var installationSize: Int {
    list("artifacts").reduce(0) { $0 + $1.n("installedSizeBytes") }
  }
}

extension LibraryStore {
  var translationContext: Int { SubtitlePreferences().contextLines }
  func modelID(_ category: String) -> String {
    let keys = [
      "asr": "offlineAsrId", "translation": "offlineTranslationId", "vad": "defaultVadId",
      "diarization": "diarizationId", "separation": "separationId",
    ]
    return UserDefaults.standard.string(forKey: category) ?? (state["defaults"] as? Record)?.s(
      keys[category] ?? "") ?? ""
  }
  func playbackOverlapMode(_ enabled: Bool) -> Int {
    playbackDuration > 0 && enabled ? 2 : 0
  }
  /// Unfinished subtitles keep the choice they began with, as another one would start a new version
  /// without the lines already heard. The setting applies to the next video or a new version.
  func captionSplit(resuming: Bool = true) -> Bool {
    SubtitlePreferences().splitOverlap(resuming: resuming ? studio : [:])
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
                            split: Bool? = nil) -> [Record] {
    let mode = playbackOverlapMode(split ?? captionSplit())
    return activeResources(SubtitleResources.categories(for: mode, translate: translate && !cloudEnabled)).missing
  }

  func requirements(_ translate: Bool, _ people: Bool, _ separate: Bool = false) -> [Record] {
    if translate && cloudEnabled { return [] }
    let categories = translate ? ["translation"]
      : SubtitleResources.categories(for: people ? (separate ? 2 : 1) : 0, translate: false)
    return activeResources(categories).missing
  }
}
