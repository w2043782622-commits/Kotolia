import XCTest
@testable import Kotolia

final class OfflineResourcesTests: XCTestCase {
  func testVoiceCacheExcludedFromBackupIndependentlyOfSubtitles() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: dir) }
    XCTAssertTrue(Core.prepareVoiceDirectory(in: dir))
    let voices = dir.appending(path: "voices")
    let attributes = try voices.resourceValues(forKeys: [.isExcludedFromBackupKey])
    XCTAssertEqual(attributes.isExcludedFromBackup, true)
    let file = dir.appending(path: "kotolia.sqlite")
    try Data().write(to: file)
    XCTAssertFalse(Core.prepareVoiceDirectory(in: file))
    XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
  }

  private let catalog: [Record] = [
    ["id": "voice", "category": "asr", "ready": true, "size": 125,
     "artifacts": [["installedSizeBytes": 150]]],
    ["id": "text", "category": "translation", "ready": false, "size": 200,
     "artifacts": [["installedSizeBytes": 250], ["installedSizeBytes": 20]]],
    ["id": "blocked", "category": "translation", "unavailable": true],
  ]
  private let packs: [Record] = [["id": "daily", "members": [["id": "voice"], ["id": "text"]]]]

  private func withPreferences(_ test: (SubtitlePreferences) throws -> Void) throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try test(SubtitlePreferences(defaults))
  }

  func testLanguageAndTranslationSettingsKeepTheirOwnDefaultsAndEmptyValues() throws {
    try withPreferences { prefs in
      XCTAssertEqual(prefs.target, "zh-CN")
      XCTAssertEqual(prefs.language, "auto")
      XCTAssertEqual(prefs.style, "natural")
      XCTAssertEqual(prefs.prompt(fallback: "default"), "")
      prefs.defaults.set(true, forKey: "promptEnabled")
      XCTAssertEqual(prefs.prompt(fallback: " default "), "default")
      prefs.defaults.set("", forKey: "translationPrompt")
      prefs.defaults.set("ja", forKey: "target")
      prefs.defaults.set("en", forKey: "language")
      prefs.defaults.set("zh-Hans", forKey: "appLanguage")
      prefs.defaults.set("literal", forKey: "style")
      XCTAssertEqual(prefs.target, "ja")
      XCTAssertEqual(prefs.language, "en")
      XCTAssertEqual(prefs.style, "literal")
      XCTAssertEqual(prefs.prompt(fallback: "default"), "")
    }
  }

  func testDailyAndOriginalOnlyDependencies() {
    XCTAssertEqual(SubtitleResources.categories(for: 0, translate: true), ["vad", "asr", "translation"])
    XCTAssertEqual(SubtitleResources.categories(for: 0, translate: false), ["vad", "asr"])
    XCTAssertEqual(SubtitleResources.categories(for: 1, translate: false), ["vad", "asr", "diarization"])
    XCTAssertEqual(SubtitleResources.categories(for: 2, translate: true),
                   ["vad", "asr", "diarization", "separation", "translation"])
  }

  func testSharedTranslationMigratesOnceWithoutSendingPrivateLocalInstructions() throws {
    try withPreferences { prefs in
      let defaults = prefs.defaults
      XCTAssertEqual(prefs.contextLines, 10)
      defaults.set(true, forKey: "promptEnabled")
      defaults.set("local only", forKey: "translationPrompt")
      var legacy = CloudOptions()
      legacy.contextLines = 0
      prefs.shareTranslationSettings(legacy: legacy)
      XCTAssertFalse(defaults.bool(forKey: "promptEnabled"))
      XCTAssertEqual(defaults.string(forKey: "translationPrompt"), "local only")
      XCTAssertEqual(prefs.contextLines, 0)
      defaults.set(13, forKey: "contextLines")
      defaults.set("shared", forKey: "translationPrompt")
      prefs.shareTranslationSettings(legacy: legacy)
      XCTAssertEqual(prefs.contextLines, 13)
      XCTAssertEqual(defaults.string(forKey: "translationPrompt"), "shared")
    }
    try withPreferences { prefs in
      var legacy = CloudOptions()
      legacy.prompt = "existing instructions"
      legacy.contextLines = 17
      prefs.shareTranslationSettings(legacy: legacy)
      XCTAssertTrue(prefs.defaults.bool(forKey: "promptEnabled"))
      XCTAssertEqual(prefs.defaults.string(forKey: "translationPrompt"), legacy.prompt)
      XCTAssertEqual(prefs.contextLines, 17)
    }
  }

  func testUnfinishedSubtitlesKeepTheirOverlapChoice() throws {
    try withPreferences { prefs in
      for setting in [true, false] {
        prefs.defaults.set(setting, forKey: "splitOverlappingSpeech")
        XCTAssertTrue(prefs.splitOverlap(resuming: SubtitleVersion(["watch": true, "watchSplit": true])))
        XCTAssertFalse(prefs.splitOverlap(resuming: SubtitleVersion(["watch": true, "watchSplit": false])))
        XCTAssertEqual(prefs.splitOverlap(resuming: SubtitleVersion(["watch": false, "watchSplit": false])), setting)
        XCTAssertEqual(prefs.splitOverlap(resuming: SubtitleVersion([:])), setting)
      }
    }
  }

  func testSplittingVoicesWaitsForItsModels() throws {
    let separation: [Record] = [["id": "split", "category": "separation"]]
    try withPreferences { prefs in
      prefs.finishSplitOverlap(separation.map(ModelRecord.init))
      XCTAssertFalse(prefs.splitOverlap)
      prefs.splitOverlapWhenReady()
      XCTAssertFalse(prefs.splitOverlap)
      prefs.finishSplitOverlap([ModelRecord(["id": "text", "category": "translation"])])
      XCTAssertFalse(prefs.splitOverlap)
      prefs.finishSplitOverlap(separation.map(ModelRecord.init))
      XCTAssertTrue(prefs.splitOverlap)
      prefs.setSplitOverlap(false)
      prefs.finishSplitOverlap(separation.map(ModelRecord.init))
      XCTAssertFalse(prefs.splitOverlap)
    }
  }

  func testPlaybackPlanIncludesOnlyNeededResources() {
    func categories(translate: Bool, resume: Bool = false, automatic: Bool = false, cloud: Bool = false) -> [String] {
      SubtitleResources.inferenceCategories(translate: translate, resumeWatch: resume,
                                             manual: 1, playback: 2, automaticTranslation: automatic, cloud: cloud)
    }
    XCTAssertEqual(categories(translate: false), ["vad", "asr", "diarization"])
    XCTAssertEqual(categories(translate: false, automatic: true), ["vad", "asr", "diarization", "translation"])
    XCTAssertEqual(categories(translate: false, automatic: true, cloud: true), ["vad", "asr", "diarization"])
    XCTAssertEqual(categories(translate: true), ["translation"])
    XCTAssertEqual(categories(translate: true, cloud: true), [])
    XCTAssertEqual(categories(translate: true, resume: true), ["vad", "asr", "diarization", "separation", "translation"])
    XCTAssertEqual(categories(translate: true, resume: true, cloud: true), ["vad", "asr", "diarization", "separation"])
  }

  func testAutomaticSetupResumeOmitsObsoleteLocalMTWithoutChangingManualPacks() throws {
    let previous = try XCTUnwrap(ModelSetup(id: "prepare:voice,text", catalog: catalog.map(ModelRecord.init), packs: packs))
    XCTAssertNil(previous.resuming(automatic: true, localTranslation: false))
    XCTAssertEqual(previous.resuming(automatic: false, localTranslation: false)?.id, previous.id)
    XCTAssertEqual(previous.resuming(automatic: true, localTranslation: true)?.id, previous.id)
    var pending = catalog
    pending[0]["ready"] = false
    let partial = try XCTUnwrap(ModelSetup(id: "prepare:voice,text", catalog: pending.map(ModelRecord.init), packs: packs))
    XCTAssertEqual(partial.resuming(automatic: true, localTranslation: false)?.id, "prepare:voice")
    let explicit = try XCTUnwrap(ModelSetup(id: "daily", catalog: catalog.map(ModelRecord.init), packs: packs))
    XCTAssertEqual(explicit.resuming(automatic: true, localTranslation: false)?.id, "daily")
  }

  func testPausedSetupKeepsLegacyChoicesAndDoesNotPersistPlaybackDetails() throws {
    let old = Data(#"{"id":"daily","total":200,"bytes":100,"paused":true,"verifying":false}"#.utf8)
    let restored = try JSONDecoder().decode(PackDownload.self, from: old)
    XCTAssertNil(restored.automatic)
    XCTAssertEqual(restored.fraction, 0.5)
    let pending = PlaybackPreparation(media: "one", run: "run", translation: "v",
                                      plan: "prepare:voice", automatic: true) { _ in }
    let studio: Record = ["run": "run", "translation": "v"]
    XCTAssertTrue(pending.matches(media: "one", version: SubtitleVersion(studio)))
    XCTAssertFalse(pending.matches(media: "two", version: SubtitleVersion(studio)))
    XCTAssertFalse(pending.matches(media: "one", version: SubtitleVersion(["run": "run", "translation": "other"])))
    XCTAssertFalse(pending.matches(media: "one", version: SubtitleVersion(["run": "other", "translation": "v"])))
  }

  func testReopeningOriginalOnlyModePreservesAutomaticTranslationPreference() throws {
    try withPreferences { prefs in
      XCTAssertTrue(prefs.autoTranslate)
      prefs.defaults.set(true, forKey: "autoTranslate")
      prefs.defaults.set("original", forKey: "subtitleMode")
      XCTAssertFalse(prefs.autoTranslate)
      prefs.defaults.set("bilingual", forKey: "subtitleMode")
      XCTAssertTrue(prefs.autoTranslate)
      prefs.defaults.set(false, forKey: "autoTranslate")
      XCTAssertFalse(prefs.autoTranslate)
      prefs.defaults.set("NO", forKey: "autoTranslate")
      XCTAssertFalse(prefs.autoTranslate)
      prefs.defaults.set("YES", forKey: "autoTranslate")
      XCTAssertTrue(prefs.autoTranslate)
    }
  }

  func testAutomaticSpeakerAnalysisOverridesLegacyModes() throws {
    try withPreferences { prefs in
      prefs.defaults.set("dialogue", forKey: "modelPack")
      prefs.defaults.set(true, forKey: "people")
      let setup = try XCTUnwrap(ModelSetup(id: "daily", catalog: catalog.map(ModelRecord.init), packs: packs))
      XCTAssertEqual(setup.resources.downloadBytes, 200)
      XCTAssertEqual(setup.resources.additionalBytes, 270)
      XCTAssertEqual(setup.resources.totalBytes, 420)
      XCTAssertNil(prefs.defaults.string(forKey: "translation"))
      setup.commit(to: prefs)
      XCTAssertEqual(prefs.watchMode, 0)
      XCTAssertEqual(prefs.manualMode, 0)
      XCTAssertEqual(prefs.defaults.string(forKey: "translation"), "text")
      prefs.defaults.set(0, forKey: "watchSpeakerMode")
      prefs.select(catalog.map(ModelRecord.init), pack: "dialogue")
      XCTAssertEqual(prefs.watchMode, 0)
      XCTAssertEqual(prefs.manualMode, 0)
    }
  }

  func testGlobalOverlapControlsManualAndPlaybackResources() throws {
    try withPreferences { prefs in
      XCTAssertFalse(prefs.splitOverlap)
      XCTAssertEqual(SubtitleResources.categories(for: prefs.manualMode, translate: false), ["vad", "asr"])
      XCTAssertEqual(prefs.watchMode, 0)
      prefs.defaults.set(true, forKey: "splitOverlappingSpeech")
      XCTAssertEqual(prefs.manualMode, 2)
      XCTAssertEqual(prefs.watchMode, 2)
      XCTAssertEqual(SubtitleResources.categories(for: prefs.watchMode, translate: false),
                     ["vad", "asr", "diarization", "separation"])
    }
  }

  func testResumedDownloadsCannotSelectModelsOrInstallUnknownIDs() throws {
    let preparing = try XCTUnwrap(ModelSetup(id: "prepare:voice,text", catalog: catalog.map(ModelRecord.init), packs: packs))
    try withPreferences { prefs in
      prefs.defaults.set("previous", forKey: "translation")
      preparing.commit(to: prefs)
      XCTAssertEqual(prefs.defaults.string(forKey: "translation"), "previous")
      XCTAssertNil(prefs.defaults.object(forKey: "watchSpeakerMode"))
      let change = try XCTUnwrap(ModelSetup(id: "select:text", catalog: catalog.map(ModelRecord.init), packs: packs))
      change.commit(to: prefs)
      XCTAssertEqual(prefs.defaults.string(forKey: "translation"), "text")
    }
    for id in ["prepare:", "prepare:voice,retired", "prepare:text,text", "select:blocked", "obsolete"] {
      XCTAssertNil(ModelSetup(id: id, catalog: catalog.map(ModelRecord.init), packs: packs))
    }
  }
}
