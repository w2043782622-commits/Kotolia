import XCTest
@testable import Kotolia

final class PlaybackCaptionsTests: XCTestCase {
  func testDelayedFastPlaybackAndRealSeeks() {
    XCTAssertFalse(CaptionScheduling.isSeek(from: 29400, to: 32400, elapsedMs: 1000))
    XCTAssertTrue(CaptionScheduling.isSeek(from: 29400, to: 42400, elapsedMs: 200))
    XCTAssertTrue(CaptionScheduling.isSeek(from: 32400, to: 29400, elapsedMs: 100))
    XCTAssertFalse(CaptionScheduling.isSeek(from: 32400, to: 32100, elapsedMs: 100))
  }

  func testWindowsFollowThePlayheadBeforeBackfill() {
    let windows: [Record] = [["anchor": 0, "end": 15000], ["anchor": 30000, "end": 45000],
                             ["anchor": 45000, "end": 60000]]
    XCTAssertEqual(CaptionScheduling.next(windows, at: 17000), 1)
    XCTAssertEqual(CaptionScheduling.next(windows, at: 44999), 1)
    XCTAssertEqual(CaptionScheduling.next(windows, at: 45000), 2)
    XCTAssertEqual(CaptionScheduling.next(windows, at: 60000), 0)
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
    XCTAssertNil(task(false, false, "watch", false))
    XCTAssertNil(task(false, false, "translate", false))
    XCTAssertEqual(task(false, false, "translate", true), "translate")
    XCTAssertEqual(task(false, false, "watch", true), "translate")
    XCTAssertEqual(task(false, true, "watch", false), "watch")
    XCTAssertEqual(task(true, false, "none", false), "watch")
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
