import Foundation

struct PackDownload: Codable {
  let id: String
  let total: Int
  var bytes: Int
  var paused: Bool
  var verifying = false
  var automatic: Bool?
  var fraction: Double { min(1, Double(bytes) / Double(max(1, total))) }
  static let key = "pausedModelPack"
  static func restored() -> Self? {
    guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
    return try? JSONDecoder().decode(Self.self, from: data)
  }
}

/// Persist only catalog IDs. A resumed download resolves the current pinned artifacts.
/// Legacy records contain just the pack ID and keep their original meaning.
struct ModelSetup: Identifiable {
  enum Selection: Equatable {
    case keepCurrent
    case selectModel
    case pack(String)
  }

  let id: String
  let selection: Selection
  let resources: SubtitleResources

  init?(id: String, catalog: [Record], packs: [Record]) {
    let ids: [String]
    if id.hasPrefix("prepare:") {
      selection = .keepCurrent
      ids = id.dropFirst("prepare:".count).split(separator: ",").map(String.init)
    } else if id.hasPrefix("select:") {
      selection = .selectModel
      ids = [String(id.dropFirst("select:".count))]
    } else {
      guard let pack = packs.first(where: { $0.identifier == id }) else { return nil }
      selection = .pack(id)
      ids = pack.list("members").map(\.identifier)
    }
    let members = ids.compactMap { id in
      catalog.first { $0.identifier == id && $0.n("unavailable") == 0 }
    }
    guard !ids.isEmpty, members.count == ids.count, Set(ids).count == ids.count else { return nil }
    self.id = id
    resources = SubtitleResources(models: members)
  }

  func resuming(automatic: Bool, localTranslation: Bool) -> ModelSetup? {
    guard automatic, !localTranslation, selection == .keepCurrent else { return self }
    let retained = resources.models.filter { $0.s("category") != "translation" }
    guard retained.contains(where: { $0.n("ready") == 0 }) else { return nil }
    return ModelSetup(id: "prepare:" + retained.map(\.identifier).joined(separator: ","),
                      catalog: retained, packs: [])
  }

  func commit(to preferences: SubtitlePreferences) {
    switch selection {
    case .keepCurrent: break
    case .selectModel: preferences.select(resources.models)
    case .pack(let id): preferences.select(resources.models, pack: id)
    }
  }
}

extension LibraryStore {
  func setup(_ id: String) -> ModelSetup? {
    ModelSetup(id: id, catalog: models, packs: state.list("modelPacks"))
  }

  func preparationPlan(_ missing: [Record]) -> ModelSetup? {
    if let paused = packDownload, paused.paused, let prior = setup(paused.id),
       prior.selection == .keepCurrent,
       Set(prior.resources.missing.map(\.identifier)) == Set(missing.map(\.identifier)) {
      return prior
    }
    let key = "prepare:" + missing.map(\.identifier).joined(separator: ",")
    return setup(key)
  }

  func prepareResources(_ missing: [Record]) {
    if let request = preparationPlan(missing) { useSetup(request) }
  }

  func resumedSetup(_ download: PackDownload) -> ModelSetup? {
    guard let prior = setup(download.id) else { return nil }
    if let playbackDownload, playbackDownload.id == download.id { return prior }
    // Respect explicit selections and legacy checkpoints. A previous automatic
    // playback prompt should not install a now-unneeded local translator.
    return prior.resuming(automatic: download.automatic == true,
                          localTranslation: autoTranslate && !cloudEnabled)
  }

  func resumeSetup(_ plan: ModelSetup, for download: PackDownload) {
    guard !hasActiveTask, packDownload?.id == download.id else { return }
    if download.id != plan.id { discardPausedSetup() }
    useSetup(plan, automatic: download.automatic == true)
  }

  func useSetup(_ setup: ModelSetup, automatic: Bool = false, ready: @escaping () -> Void = {}) {
    guard !hasActiveTask else { return }
    let remaining = setup.resources.downloadBytes
    let previous = packDownload?.id == setup.id ? packDownload : nil
    let suspended = previous == nil ? packDownload : nil
    let total = max(remaining, previous?.total ?? 0)
    let base = total - remaining
    let prefs = UserDefaults.standard
    var checkpoint = PackDownload(id: setup.id, total: total,
                                  bytes: max(base, previous?.bytes ?? 0), paused: true)
    checkpoint.automatic = automatic
    if total > 0 { prefs.set(try? JSONEncoder().encode(checkpoint), forKey: PackDownload.key) }
    checkpoint.paused = false
    packDownload = checkpoint
    perform(AppLanguage.text("Preparing download…")) {
      var applied = false
      defer {
        if applied {
          self.packDownload = suspended
          if let suspended {
            prefs.set(try? JSONEncoder().encode(suspended), forKey: PackDownload.key)
          } else {
            prefs.removeObject(forKey: PackDownload.key)
          }
        } else if var paused = self.packDownload {
          paused.paused = true
          paused.verifying = false
          self.packDownload = paused
          prefs.set(try? JSONEncoder().encode(paused), forKey: PackDownload.key)
        }
      }
      var offset = base
      for model in setup.resources.missing {
        try Task.checkCancellation()
        self.packDownload?.verifying = false
        try await self.install(model, packOffset: offset)
        offset += model.n("size")
      }
      if setup.selection != .keepCurrent, setup.resources.models.contains(where: {
        $0.s("category") == "translation" && $0.identifier != self.modelID("translation")
      }) {
        _ = try await Core.call("releaseTranslation")
      }
      try Task.checkCancellation()
      setup.commit(to: SubtitlePreferences())
      SubtitlePreferences().finishSplitOverlap(setup.resources.models)
      if setup.selection == .selectModel, setup.resources.models.first?.s("category") == "translation",
         self.cloudEnabled {
        self.setCloudEnabled(false)
      }
      applied = true
      self.note = setup.selection == .keepCurrent
        ? AppLanguage.text("Offline resources ready") : AppLanguage.text("Model setup applied")
      ready()
    }
  }

  func discardPausedSetup() {
    guard packDownload?.paused == true else { return }
    packDownload = nil
    UserDefaults.standard.removeObject(forKey: "splitOverlapPending")
    UserDefaults.standard.removeObject(forKey: PackDownload.key)
  }
}
