import Foundation

struct PackDownload: Codable {
  let id: String
  let total: Int
  var bytes: Int
  var paused: Bool
  var verifying = false
  var automatic: Bool?
  var fraction: Double { min(1, Double(bytes) / Double(max(1, total))) }
  static func restored(_ defaults: UserDefaults = .standard) -> Self? {
    guard let data = defaults[.pausedModelPack] else { return nil }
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

  init?(id: String, catalog: [ModelRecord], packs: [Record]) {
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
      catalog.first { $0.identifier == id && !$0.unavailable }
    }
    guard !ids.isEmpty, members.count == ids.count, Set(ids).count == ids.count else { return nil }
    self.id = id
    resources = SubtitleResources(models: members)
  }

  func resuming(automatic: Bool, localTranslation: Bool) -> ModelSetup? {
    guard automatic, !localTranslation, selection == .keepCurrent else { return self }
    let retained = resources.models.filter { $0.category != "translation" }
    guard retained.contains(where: { !$0.ready }) else { return nil }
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

extension ModelHost {
  func setup(_ id: String) -> ModelSetup? {
    ModelSetup(id: id, catalog: models, packs: state.modelPacks)
  }

  func preparationPlan(_ missing: [ModelRecord]) -> ModelSetup? {
    if let paused = packDownload, paused.paused, let prior = setup(paused.id),
       prior.selection == .keepCurrent,
       Set(prior.resources.missing.map(\.identifier)) == Set(missing.map(\.identifier)) {
      return prior
    }
    let key = "prepare:" + missing.map(\.identifier).joined(separator: ",")
    return setup(key)
  }

  func prepareResources(_ missing: [ModelRecord]) {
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
    let base = modelManager.begin(setup.id, remaining: setup.resources.downloadBytes, automatic: automatic)
    perform(.models, AppLanguage.text("Preparing download…")) {
      var applied = false
      defer { self.modelManager.finish(applied: applied) }
      var offset = base
      for model in setup.resources.missing {
        try Task.checkCancellation()
        self.modelManager.verifying(false)
        try await self.install(model, packOffset: offset)
        offset += model.transferBytes
      }
      if setup.selection != .keepCurrent, setup.resources.models.contains(where: {
        $0.category == "translation" && $0.identifier != self.modelID("translation")
      }) {
        _ = try await Core.call(.releaseTranslation)
      }
      try Task.checkCancellation()
      setup.commit(to: SubtitlePreferences())
      SubtitlePreferences().finishSplitOverlap(setup.resources.models)
      if setup.selection == .selectModel, setup.resources.models.first?.category == "translation",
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
    modelManager.discardPaused()
  }
}
