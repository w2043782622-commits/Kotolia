import Combine
import XCTest
@testable import Kotolia

final class TaskCoordinatorTests: XCTestCase {
  @MainActor func testOnlyCurrentSelectionCanPublishAndReaderChangesAreSilent() throws {
    let store = LibraryStore()
    store.select(["id": "A"])
    store.beginCaptions(.bilingual, follow: true)
    store.captionTask.input = .listening
    let run = try XCTUnwrap(store.tasks.begin(.watch, media: "A", revision: store.subtitleRevision, label: ""))
    store.tasks.started(run)
    XCTAssertTrue(store.captionActive)
    var changes = 0
    let observation = store.objectWillChange.sink { changes += 1 }
    defer { observation.cancel() }
    let window = try XCTUnwrap(CaptionWindow(["anchor": 0, "end": 30_000]))
    store.captionTask.attempt = WindowAttempt(window)
    store.captionTask.attempt = nil
    XCTAssertEqual(changes, 0)
    store.captionProgress.processed = 250
    XCTAssertGreaterThan(changes, 0)
    store.subtitles.reset()
    XCTAssertFalse(store.captionActive)
    XCTAssertFalse(store.tasks.ownsSelection("A", store.subtitleRevision))
    store.tasks.finishing(run, .cancelled)
    store.tasks.release(run)
  }

  @MainActor func testStopRetainsOwnershipUntilTheOriginalWorkerReturns() async throws {
    let store = LibraryStore()
    let entered = expectation(description: "Worker entered")
    var resume: CheckedContinuation<Void, Never>?
    store.perform(.cloud, "First") {
      await withCheckedContinuation { continuation in
        resume = continuation
        entered.fulfill()
      }
    }
    let first = try XCTUnwrap(store.tasks.owner)
    let worker = try XCTUnwrap(first.worker)
    await fulfillment(of: [entered], timeout: 5)
    store.cancel()
    store.cancel()
    XCTAssertNil(first.cancellation)
    XCTAssertTrue(store.stopping)
    store.perform(.copying, "Second") { XCTFail("Started during cancellation") }
    XCTAssertTrue(store.tasks.owner === first)
    resume?.resume()
    await worker.value
    XCTAssertEqual(store.tasks.lastOutcome, .cancelled)
    XCTAssertFalse(store.taskRunning)
    store.perform(.models, "Next") { throw CoreFailure(raw: "", code: "model_required") }
    let next = try XCTUnwrap(store.tasks.owner?.worker)
    await next.value
    XCTAssertEqual(store.tasks.lastOutcome, .failed(code: "model_required"))
    XCTAssertEqual(store.tasks.phase, .idle)
  }

  func testAllOperationsKeepExclusiveOwnershipUntilCleanup() throws {
    for kind in LibraryTask.allCases {
      var tasks = TaskCoordinator()
      let run = try XCTUnwrap(tasks.begin(kind, media: "A", revision: 2, label: ""))
      XCTAssertTrue(tasks.busy)
      XCTAssertEqual(tasks.phase, .preparing)
      XCTAssertEqual(run.usesCore, kind != .cloud)
      tasks.started(run)
      tasks.label = "Changed"
      XCTAssertEqual(tasks.phase, .running)
      for other in LibraryTask.allCases {
        XCTAssertNil(tasks.begin(other, media: "B", revision: 3, label: ""))
      }
      XCTAssertTrue(tasks.stop() === run)
      XCTAssertNil(tasks.stop())
      tasks.started(run)
      XCTAssertEqual(tasks.phase, .cancelling)
      tasks.finishing(run, .failed(code: "audio_decode_failed"))
      XCTAssertNil(tasks.stop())
      XCTAssertNil(tasks.begin(kind, media: "A", revision: 2, label: ""))
      tasks.release(run)
      XCTAssertEqual(tasks.lastOutcome, .cancelled)
      XCTAssertFalse(tasks.busy)
    }
  }

  func testLateCleanupCannotReleaseAnotherOwnerEvenOnTheSameMedia() throws {
    var tasks = TaskCoordinator()
    let old = try XCTUnwrap(tasks.begin(.watch, media: "A", revision: 1, label: ""))
    XCTAssertTrue(tasks.stop() === old)
    tasks.finishing(old, .cancelled)
    tasks.release(old)
    let current = try XCTUnwrap(tasks.begin(.watch, media: "A", revision: 3, label: ""))
    XCTAssertFalse(tasks.ownsSelection("A", 1))
    XCTAssertTrue(tasks.ownsSelection("A", 3))
    XCTAssertFalse(old.matches("A", 3))
    XCTAssertFalse(old.matches("B", 1))
    XCTAssertTrue(current.matches("A", 3))
    tasks.finishing(old, .succeeded)
    tasks.release(old)
    XCTAssertTrue(tasks.owner === current)
    tasks.finishing(current, .failed(code: "source_changed"))
    tasks.release(current)
    XCTAssertEqual(tasks.lastOutcome, .failed(code: "source_changed"))
    XCTAssertEqual(tasks.phase, .idle)
  }
}
