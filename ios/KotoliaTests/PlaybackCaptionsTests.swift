import XCTest
@testable import Kotolia

final class PlaybackCaptionsTests: XCTestCase {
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
