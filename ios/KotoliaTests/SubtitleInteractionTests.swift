import XCTest
@testable import Kotolia

final class SubtitleInteractionTests: XCTestCase {
  private let rows: [Record] = [
    ["id": 11, "start": 50, "end": 150, "text": "First", "translation": "最初", "edited": 1],
    ["id": 17, "start": 50, "end": 100, "text": "Second", "translation": "次", "edited": 0],
    ["id": 21, "start": 200, "end": 350, "text": "Third"],
  ]

  func testSearchReplacesOnlyAnAnchorThatIsMissingFromTheResults() {
    let timeline = SubtitleTimeline(rows)
    var cursor = SubtitleCursor(query: "Second", position: 21, browsing: true, searching: true)
    XCTAssertEqual(cursor.reconcileSearch(timeline.filtered(by: cursor.query)), 17)
    XCTAssertEqual(cursor.position, 17)
    XCTAssertNil(cursor.reconcileSearch(timeline.rows))
    XCTAssertEqual(cursor.position, 17)
    XCTAssertNil(cursor.reconcileSearch([]))
    XCTAssertNil(cursor.position)
    cursor.locate()
    XCTAssertNil(cursor.reconcileSearch(timeline.rows))
    cursor.restore()
    XCTAssertEqual(cursor.reconcileSearch(timeline.filtered(by: cursor.query)), 17)
  }

  func testRegenerationSelectsOnlyOverlappingWindowsWithOneInitSegment() throws {
    let request = CueRequest(snapshot: SubtitleSnapshot(["offset": 100, "run": "run", "selectionGeneration": 3]),
                             row: SubtitleCue(record: ["id": 7, "start": 800, "end": 1000]))
    let windows: [Record] = (0...2).map { index in
      let parts: [Record] = [["init": true], ["sequence": index]]
      return ["anchor": index * 1000, "end": (index + 1) * 1000, "parts": parts]
    }
    XCTAssertEqual(request.start, 900)
    let window = try XCTUnwrap(request.window(in: windows))
    XCTAssertEqual(window.n("anchor"), 0)
    XCTAssertEqual(window.n("end"), 2000)
    XCTAssertEqual(window.list("parts").count, 3)
    XCTAssertNil(request.window(in: Array(windows.dropFirst(2))))
  }

  func testPollingReusesSourceTimesButRefreshesSearchAndNewRuns() {
    XCTAssertFalse(SubtitleSnapshot().isLoaded)
    let source = SubtitleSnapshot(["run": "a", "rows": rows])
    XCTAssertTrue(source.timeline.filtered(by: "edited").isEmpty)
    var translated = rows
    translated[0]["translation"] = "edited"
    let changed = SubtitleSnapshot(["run": "a", "rows": translated], previous: source.reference)
    XCTAssertEqual(changed.timeline.selection(at: 75).active, [0, 1])
    XCTAssertEqual(changed.timeline.filtered(by: "edited").map(\.cueID), [11])
    translated.append(["id": 92, "start": 500, "end": 750])
    let appended = SubtitleSnapshot(["run": "a", "rows": translated], previous: source.reference)
    XCTAssertEqual(appended.timeline.selection(at: 600).active, [3])
    translated[3]["start"] = 680
    let edited = SubtitleSnapshot(["run": "b", "rows": translated], previous: appended.reference)
    XCTAssertTrue(edited.timeline.selection(at: 600).active.isEmpty)
  }

  func testLocationWorksBeforeDuringAndAfterOverlappingLines() {
    let timeline = SubtitleTimeline(rows)
    XCTAssertEqual(SubtitleTimeline([]).selection(at: 0), CueSelection(active: [], location: nil))
    XCTAssertEqual(timeline.selection(at: -10), CueSelection(active: [], location: 0))
    XCTAssertEqual(timeline.selection(at: 50), CueSelection(active: [0, 1], location: 0))
    XCTAssertEqual(timeline.selection(at: 100), CueSelection(active: [0], location: 0))
    XCTAssertEqual(timeline.selection(at: 150), CueSelection(active: [], location: 2))
    XCTAssertEqual(timeline.selection(at: 500), CueSelection(active: [], location: 2))
    XCTAssertEqual(timeline.filtered(by: "次").map(\.cueID), [17])
    XCTAssertEqual(timeline.filtered(by: "FIRST").map(\.cueID), [11])
  }

  func testLongOverlapsAndOffsets() {
    var long: [Record] = [["id": 100, "start": 0, "end": 7200000]]
    for i in 1...1000 { long.append(["id": i + 100, "start": i * 1000, "end": i * 1000 + 500]) }
    let timeline = SubtitleTimeline(long)
    let offset = -150
    XCTAssertEqual(timeline.selection(at: 999850 - offset).active, [0, 1000])
    XCTAssertEqual(SubtitleTimeline.text(rows[2], mode: "translation"), "Third")
    XCTAssertEqual(SubtitleTimeline.text(rows[0], mode: "bilingual"), "最初\nFirst")
  }

  func testLocateTemporarilyExitsSearchAndRestoresFollowing() {
    var cursor = SubtitleCursor(query: "hi", browsing: true)
    cursor.locate()
    XCTAssertEqual(cursor.query, "")
    XCTAssertFalse(cursor.browsing)
    cursor.locate()
    cursor.restore()
    XCTAssertEqual(cursor.query, "hi")
    XCTAssertTrue(cursor.browsing)
  }

  func testCoverageNeverCountsSkippedTimeAndDeduplicatesCachedWindows() {
    let ranges = [0..<100, 80..<170, 80..<100, 170..<300, 900..<1000]
    let coverage = WindowCoverage(ranges: ranges, completed: [0, 80, 900])
    XCTAssertEqual(coverage.covered, 270)
    XCTAssertEqual(coverage.open, [170..<300])
    XCTAssertEqual(CaptionProgress(coverage: coverage, streaming: true).fraction, 0.27)
    XCTAssertNil(CaptionProgress(duration: 100, streaming: true).fraction)
  }

  func testListeningAndTranslatingAreCountedInLayers() {
    let coverage = WindowCoverage(ranges: [0..<100, 100..<200], completed: [0])
    let rows: [Record] = [["start": 10, "end": 90], ["start": 110, "end": 150], ["start": 190, "end": 230]]
    XCTAssertEqual(coverage.heard(in: []), 100)
    XCTAssertEqual(coverage.heard(in: Array(rows.prefix(2)).map(SubtitleCue.init)), 150)
    XCTAssertEqual(coverage.heard(in: rows.map(SubtitleCue.init)), 200)
    let progress = CaptionProgress(phase: "recognize", coverage: coverage, streaming: true)
    let source = progress.layers(studio: SubtitleSnapshot(["rows": Array(rows.prefix(2)), "required": 2]))
    XCTAssertEqual(source, CaptionLayers(heard: 150, duration: 200))
    XCTAssertEqual(source?.translatedShare, 0.75)
    let both = progress.layers(studio: SubtitleSnapshot(["rows": Array(rows.prefix(2)), "translation": "a", "translated": 1, "required": 2]))
    XCTAssertEqual(both?.translating, true)
    XCTAssertEqual(both?.heardShare, 0.75)
    XCTAssertEqual(both?.translatedShare, 0.375)
    let fresh = CaptionProgress(phase: "recognize", coverage: coverage, streaming: true, before: "old")
    XCTAssertEqual(fresh.layers(studio: SubtitleSnapshot(["run": "old", "rows": rows, "translation": "a", "required": 3])),
                   CaptionLayers(heard: 100, duration: 200))
  }

  func testOfflineProgressUsesStageAndEligibleLines() {
    var progress = CaptionProgress()
    progress.observe(["running": true, "phase": "separate", "processedMs": 250, "totalMs": 1000])
    XCTAssertEqual(progress.fraction, 0.25)
    progress.observe(["running": true, "phase": "translate", "required": 12, "translated": 6])
    XCTAssertEqual(progress.phase, "translate")
    XCTAssertEqual(progress.fraction, 0.5)
    progress.observe(["running": false])
    XCTAssertEqual(progress.fraction, 0.5)
  }

  func testLineInstructionsAndRebuildDoNotAlterPendingDefaults() {
    let line = TranslationIntent.line(17, instructions: "  concise  ").options(defaultPrompt: "default")
    XCTAssertEqual(line.s("mode"), "line")
    XCTAssertEqual(line.n("cue"), 17)
    XCTAssertEqual(line.s("translationPrompt"), "concise")
    XCTAssertEqual(line["foreignOnly"] as? Bool, false)
    let all = TranslationIntent.all(preserveEdits: true).options(defaultPrompt: "")
    XCTAssertEqual(all.s("mode"), "all")
    XCTAssertEqual(all["preserveEdits"] as? Bool, true)
    let pending = TranslationIntent.pending.options(defaultPrompt: "default")
    XCTAssertEqual(pending.s("mode"), "continue")
    XCTAssertEqual(pending.s("translationPrompt"), "default")
    XCTAssertEqual(pending["foreignOnly"] as? Bool, true)
  }

  func testEditsInvalidateOnlyStaleTargetOfChangedLine() {
    let item = SubtitleCue(record: rows[1])
    let original = item.editedRow(text: "Corrected", translation: "次", speaker: "A", start: 50, end: 120)
    XCTAssertEqual(original.translation, "")
    let timing = item.editedRow(text: "Second", translation: "次", speaker: "B", start: 50, end: 120)
    XCTAssertEqual(timing.record["edited"] as? Int, 0)
    let manual = item.editedRow(text: "Corrected", translation: "修正", speaker: "A", start: 50, end: 120)
    XCTAssertEqual(manual.record["edited"] as? Int, 1)
    XCTAssertEqual(manual.translation, "修正")
    XCTAssertEqual(manual.cueID, 17)
    let selection = TranslationSelection(snapshot: SubtitleSnapshot(["rows": rows, "translation": "x", "versions": [["id": "x", "name": "demo"]]]))
    XCTAssertEqual(selection.affected, 2)
    XCTAssertEqual(selection.edited, 1)
  }
}
