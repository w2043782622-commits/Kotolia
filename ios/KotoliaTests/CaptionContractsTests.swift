import XCTest
@testable import Kotolia

final class CaptionContractsTests: XCTestCase {
  func testSnapshotDistinguishesUnloadedFromEmptyAndKeepsUnknownActionsInert() {
    XCTAssertFalse(SubtitleSnapshot().isLoaded)
    let snapshot = SubtitleSnapshot(["rows": [Record](), "offset": -350, "playbackAction": "future"])
    XCTAssertTrue(snapshot.isLoaded)
    XCTAssertTrue(snapshot.timeline.rows.isEmpty)
    XCTAssertEqual(snapshot.offsetMs, -350)
    XCTAssertEqual(snapshot.version.playbackAction, .unknown)
    XCTAssertEqual(SubtitleVersion(["playbackAction": "watch"]).playbackAction, .watch)
  }

  func testPlaybackVersionUsesTheSelectedStyleAndOnlyTranslatesPendingText() {
    let versions: [Record] = [["id": "a"], ["id": "b", "prompt_style": "custom"]]
    var view: Record = ["versions": versions, "translation": "b", "needsTranslation": true]
    XCTAssertEqual(SubtitleVersion(view).selectedStyle, "custom")
    XCTAssertTrue(SubtitleVersion(view).pendingTranslation)
    view["watch"] = true
    XCTAssertFalse(SubtitleVersion(view).pendingTranslation)
    view["watch"] = false
    view["translationPaused"] = true
    XCTAssertFalse(SubtitleVersion(view).pendingTranslation)
    view["translation"] = "a"
    XCTAssertEqual(SubtitleVersion(view).selectedStyle, "")
  }

  func testLoadingNeverSelectsAndSelectionPreservesAnOmittedTranslation() {
    XCTAssertTrue(SubtitleCommand.load.request.args.isEmpty)
    let source = SubtitleCommand.select(run: "run").request
    XCTAssertEqual(source.op, "studio")
    XCTAssertEqual(source.args.s("run"), "run")
    XCTAssertNil(source.args["translation"])
    XCTAssertEqual(SubtitleCommand.select(run: "run", translation: "").request.args["translation"] as? String, "")
    XCTAssertEqual(SubtitleVersion([:]).selectionGeneration, 0)
    XCTAssertEqual(SubtitleVersion(["selectionGeneration": 4294967297]).selectionGeneration, 4294967297)
  }

  func testBoundaryValidationAndSparseReplies() throws {
    XCTAssertNil(CaptionWindow(["end": 10]))
    XCTAssertNil(CaptionWindow(["anchor": 10, "end": 10]))
    let row: Record = ["anchor": 10, "end": 20, "extra": true]
    let window = try XCTUnwrap(CaptionWindow(row))
    XCTAssertEqual(window.row.n("extra"), 1)
    XCTAssertTrue(window.contains(10))
    XCTAssertFalse(window.contains(20))
    XCTAssertTrue(WindowResult(row: ["deferred": true]).completed.isEmpty)
    XCTAssertTrue(WindowResult(row: ["prefetched": true]).completed.isEmpty)
    let cached: [Record] = [[:], ["anchor": -1], ["anchor": 0]]
    XCTAssertEqual(WindowResult(row: ["cached": true, "completed": cached]).completed, [0])
    XCTAssertEqual(WindowResult(row: ["completed": [row]]).completed, [10])
    let version = SubtitleVersion(["watch": true, "run": "source"])
    XCTAssertEqual(version.resumeRun(fresh: false), "source")
    XCTAssertEqual(version.resumeRun(fresh: true), "")
  }

  func testCloudRecognitionCannotLeakLocalTranslationOptions() {
    let request = CaptionRequest(mediaID: "video", local: false, format: "ts", model: "asr", vad: "vad",
      edition: "edition", overlap: true, pipeline: false, automatic: false, foreignOnly: true,
      language: "ja", target: "en", style: "natural", localTranslation: false, llm: "model",
      backend: "gpu", prompt: "instructions", context: 2, fingerprint: "key", windowCount: 2,
      fromStream: false, rangeLength: 0, regenerate: nil)
    XCTAssertEqual(request.operation, "listen")
    let args = request.arguments(session: "session", priority: 40, anchor: 30, end: 60,
      nextEnd: 0, deferPast: false, preview: true, windowEnds: [])
    XCTAssertEqual(args["llm"] as? String, "")
    XCTAssertEqual(args["translationPrompt"] as? String, "")
    XCTAssertEqual(args.s("translationBackend"), "cpu")
    XCTAssertEqual(args.n("contextLines"), 0)
    XCTAssertEqual(args.n("overlapOnly"), 1)
    XCTAssertEqual(args["explicit"] as? Bool, false)
    XCTAssertNil(args["regenerate"])
  }
}
