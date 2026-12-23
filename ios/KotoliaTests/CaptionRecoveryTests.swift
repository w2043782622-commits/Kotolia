import XCTest
@testable import Kotolia

final class CaptionRecoveryTests: XCTestCase {
  @MainActor func testCacheHitDuringStatusReadNeverStartsAProducer() async throws {
    var done = false, reads = 0
    let open = try await awaitCaptionStream("current", finished: { done }, interrupted: { false }, status: {
      reads += 1
      done = true
      return "current"
    }, sleep: { XCTFail("Unexpected wait") })
    XCTAssertFalse(open)
    XCTAssertEqual(reads, 1)
    let cached = try await awaitCaptionStream("current", finished: { true }, interrupted: { false }, status: {
      XCTFail("Unexpected status read")
      return "current"
    })
    XCTAssertFalse(cached)
  }

  @MainActor func testOnlyCurrentSessionOpensAndSeekWinsDuringStatusRead() async throws {
    var waits = 0
    let open = try await awaitCaptionStream("current", finished: { false }, interrupted: { false },
      status: { waits == 0 ? "old" : "current" }, sleep: { waits += 1 })
    XCTAssertTrue(open)
    XCTAssertEqual(waits, 1)
    var interrupted = false
    do {
      _ = try await awaitCaptionStream("current", finished: { false }, interrupted: { interrupted }, status: {
        interrupted = true
        return "current"
      })
      XCTFail("The seek should cancel the producer")
    } catch is CancellationError {}
  }

  @MainActor func testBackoffBoundAndStopDuringRetry() async throws {
    var waits = [Int]()
    let value = try await retryCaption(changed: { false }, sleep: { waits.append($0) }) { attempt in
      if attempt < 2 { throw URLError(.networkConnectionLost) }
      return 12
    }
    XCTAssertEqual(value, 12)
    XCTAssertEqual(waits, [350, 700])
    var attempts = 0
    var interrupted = false
    do {
      try await retryCaption(changed: { true }, interrupted: { interrupted }, sleep: { _ in interrupted = true }) { _ in
        attempts += 1
        throw URLError(.networkConnectionLost)
      }
      XCTFail("Expected interruption")
    } catch is CancellationError {}
    XCTAssertEqual(attempts, 1)
    attempts = 0
    do {
      try await retryCaption(changed: { false }, sleep: { _ in }) { _ in
        attempts += 1
        throw URLError(.timedOut)
      }
      XCTFail("Expected bounded retry")
    } catch let error as URLError {
      XCTAssertEqual(error.code, .timedOut)
    }
    XCTAssertEqual(attempts, 3)
  }

  func testReconnectRequiresTheSameByteRangeAndEveryInterval() throws {
    let window: Record = ["anchor": 0, "end": 30]
    func plan(_ length: Int = 16, next: Int = 30, end: Int = 60) -> CaptionPlan? {
      CaptionPlan(["length": length, "windows": [window, ["anchor": next, "end": end]]])
    }
    let original = try XCTUnwrap(plan())
    XCTAssertTrue(original.matches(try XCTUnwrap(plan())))
    XCTAssertFalse(original.matches(try XCTUnwrap(plan(17))))
    XCTAssertFalse(original.matches(try XCTUnwrap(plan(next: 31))))
    XCTAssertFalse(original.matches(try XCTUnwrap(plan(end: 61))))
    XCTAssertNil(plan(next: 29))
    XCTAssertEqual(original.recognized([window, ["anchor": 30, "end": 58]]), [0])
    let seen = original.coverage([0])
    XCTAssertEqual(seen.covered, 30)
    XCTAssertEqual(seen.heard(in: [["start": 35, "end": 55], ["start": 12, "end": 29]].map(SubtitleCue.init)), 55)
  }

  @MainActor func testRepeatedSeekInvalidatesOnlyTheCurrentReader() throws {
    let window = try XCTUnwrap(CaptionWindow(["anchor": 10, "end": 20]))
    var published = 0
    let old = WindowAttempt(window) { published += 1 }
    XCTAssertFalse(old.interrupt(at: 19))
    XCTAssertTrue(old.interrupt(at: 20))
    XCTAssertFalse(old.interrupt(at: 30))
    let next = WindowAttempt(window) { published += 1 }
    XCTAssertNotEqual(old.token, next.token)
    old.confirm(20)
    next.confirm(10)
    XCTAssertEqual(published, 0)
    next.confirm(20)
    next.confirm(20)
    XCTAssertEqual(published, 1)
  }
}
