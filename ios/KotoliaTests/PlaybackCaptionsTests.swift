import XCTest
@testable import Kotolia

final class PlaybackCaptionsTests: XCTestCase {
  func testPollingKeepsSourceVisibleAndSkipsUnchangedCloudResults() {
    var poll = CaptionPollPolicy(translating: true)
    XCTAssertEqual(poll.delayMs, 60)
    for _ in 1...7 { XCTAssertFalse(poll.shouldRead(listening: true, inferring: false, firstTranslation: false)) }
    XCTAssertTrue(poll.shouldRead(listening: true, inferring: false, firstTranslation: false))
    XCTAssertTrue(poll.shouldRead(listening: true, inferring: false, firstTranslation: true))
    XCTAssertEqual(poll.delayMs, 500)
    XCTAssertTrue(poll.changed(0))
    XCTAssertFalse(poll.changed(0))
    XCTAssertTrue(poll.changed(nil))
    XCTAssertTrue(poll.changed(0))
  }

  func testPlaybackFiltersLanguagesButRegenerationKeepsTheSelectedLine() {
    let cue = CueRequest(snapshot: SubtitleSnapshot(), row: SubtitleCue(record: ["start": 5, "end": 10, "id": 1]))
    let start = CaptionStart(position: cue.start, bilingual: true, local: true, cue: cue)
    XCTAssertFalse(start.foreignOnly)
    XCTAssertEqual(start.operation, .regenerate)
    XCTAssertTrue(CaptionStart(position: 0, bilingual: false).foreignOnly)
    XCTAssertFalse(CaptionStart(position: 0, bilingual: true, includeAllLanguages: true).foreignOnly)
  }

  func testPlaybackOperationPreservesGenerationAndTranslationPolicy() {
    let flags = [false, true]
    for cue in flags {
      for bilingual in flags {
        for local in flags {
          for automatic in flags {
            let operation = CaptionOperation.playback(regenerating: cue, bilingual: bilingual,
                                                      local: local, automatic: automatic)
            XCTAssertEqual(operation.generatesTimeline, !cue)
            XCTAssertEqual(operation.allowsAutoTranslation, !cue && !bilingual && (local || automatic))
          }
        }
      }
    }
    XCTAssertFalse(CaptionOperation.translate.generatesTimeline)
    XCTAssertFalse(CaptionOperation.translate.allowsAutoTranslation)
  }

  func testSharedPlaybackContract() throws {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "caption-scheduling", withExtension: "json"))
    let cases = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? Record)
    for sample in cases.list("seeks") {
      XCTAssertEqual(CaptionScheduling.isSeek(from: sample.n("from"), to: sample.n("to"),
                                              elapsedMs: sample.n("elapsed")), sample.n("seek") == 1)
    }
    let plan = try XCTUnwrap(CaptionPlan(cases))
    let queue = try CaptionScheduler(plan.windows)
    for sample in cases.list("choices") {
      let choice = try XCTUnwrap(queue.next(at: sample.n("position"), interrupted: false))
      XCTAssertEqual(Int(choice.index), sample.n("index"))
    }
    for sample in cases.list("progress") {
      let heard = try XCTUnwrap(sample["completed"] as? [Int])
      let coverage = plan.coverage(Set(heard))
      XCTAssertEqual(coverage.heard(in: sample.list("rows").map(SubtitleCue.init)), sample.n("heard"))
    }
  }

  func testCaptionRecoveryDoesNotRetryExplicitCancellationOrBadMedia() {
    XCTAssertTrue(retryableCaptionError(URLError(.networkConnectionLost)))
    XCTAssertTrue(retryableCaptionError(URLError(.cannotConnectToHost)))
    XCTAssertTrue(retryableCaptionError(CoreFailure(raw: "", code: "audio_decode_failed")))
    XCTAssertFalse(retryableCaptionError(URLError(.cancelled)))
    XCTAssertFalse(retryableCaptionError(CoreFailure(raw: "", code: "source_changed")))
  }

  func testOpeningDoesNotStartRecognitionOrResumeAnUnfinishedRun() {
    let task = PlaybackCaptions.openingTask
    XCTAssertNil(task(false, false, .watch, false))
    XCTAssertNil(task(false, false, .translate, false))
    XCTAssertEqual(task(false, false, .translate, true), .translate)
    XCTAssertEqual(task(false, false, .watch, true), .translate)
    XCTAssertEqual(task(false, true, .watch, false), .watch)
    XCTAssertEqual(task(true, false, .none, false), .watch)
  }

  func testReadinessAndSeriesSelection() {
    let policy = PlaybackCaptions()
    policy.select(sameSeries: false)
    XCTAssertFalse(policy.consume(playing: true, ready: false))
    XCTAssertTrue(policy.consume(playing: false, ready: true))
    XCTAssertFalse(policy.consume(playing: true, ready: true))
    policy.declinedOffer = true
    policy.select(sameSeries: true)
    XCTAssertTrue(policy.declinedOffer)
    XCTAssertFalse(policy.consume(playing: false, ready: true))
    policy.stop()
    XCTAssertFalse(policy.consume(playing: true, ready: true))
    policy.select(sameSeries: false)
    XCTAssertFalse(policy.declinedOffer)
  }

  func testImportAndLiveRecognition() {
    let policy = PlaybackCaptions()
    policy.sourceReady(translate: false)
    XCTAssertFalse(policy.consume(playing: false, ready: true))
    policy.sourceReady(translate: true)
    XCTAssertTrue(policy.consume(playing: false, ready: true))
    policy.afterRecognition(translate: true, live: true)
    XCTAssertFalse(policy.consume(playing: true, ready: true))
    policy.afterRecognition(translate: true, live: false)
    XCTAssertTrue(policy.consume(playing: false, ready: true))
  }
}
