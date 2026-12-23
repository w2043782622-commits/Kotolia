import XCTest
@testable import Kotolia

@MainActor
final class DownloadTests: XCTestCase {
  func testLateTransferCleanupCannotRemoveTheNextWaitOrPreview() throws {
    let url = try XCTUnwrap(URL(string: "https://example.org/movie.mp4"))
    let store = LibraryStore()
    let previous = PlaybackDownload(url, "Test", 0, "old")
    previous.endpoint = "old"
    let current = PlaybackDownload(url, "Test", 0, "new")
    current.endpoint = "active"
    store.select(["id": "movie", "waitingForCache": current.token, "position": 80])
    store.pendingPlayback = current.token
    store.attachPreview(previous)
    store.detachPreview(previous)
    XCTAssertEqual(store.selectedMedia?.cacheToken, current.token)
    XCTAssertEqual(store.pendingPlayback, current.token)
    store.attachPreview(current)
    store.detachPreview(previous)
    XCTAssertEqual(store.selectedMedia?.preview, current.endpoint)
    XCTAssertNil(store.selectedMedia?.row["waitingForCache"])
    store.detachPreview(current)
    XCTAssertNil(store.selectedMedia?.row["preview"])
    XCTAssertEqual(store.selectedMedia?.position, 80)
    XCTAssertNil(store.pendingPlayback)
  }

  func testLivePreviewOverridesFinitePageDurationOnlyForInlineCaptions() throws {
    let source = try XCTUnwrap(URL(string: "https://example.org/event.m3u8"))
    let preview = PlaybackDownload(source, "Test", 0, "event")
    preview.endpoint = "local-preview"
    let page: Record = ["duration": 30_000, "webCaptionSource": source.absoluteString, "waitingForCache": preview.token]
    XCTAssertEqual(MediaRecord(row: page).withPreview(preview.endpoint, live: preview.live).row.n("webLive"), 0)
    preview.markLive()
    let ready = MediaRecord(row: page).withPreview(preview.endpoint, live: preview.live).row
    XCTAssertEqual(ready.n("webLive"), 1)
    XCTAssertEqual(ready.s("preview"), preview.endpoint)
    XCTAssertNil(ready["waitingForCache"])
    XCTAssertEqual(page.s("waitingForCache"), preview.token)
    XCTAssertNil(MediaRecord(row: ["url": source.absoluteString]).withPreview(preview.endpoint, live: preview.live).row["webLive"])
  }

  func testOnlyDisposablePreviewIsCancelledWhenPlayerCloses() async throws {
    var downloads = DownloadManager()
    let saved = PlaybackDownload(URL(string: "https://example.org/saved.mp4")!, "Test", 0, "saved")
    saved.preparePreview()
    saved.mediaID = "original"
    saved.worker = Task { @MainActor in }
    downloads.preview = saved
    downloads.promote(saved)
    downloads.discardPreview()
    XCTAssertNil(downloads.preview)
    XCTAssertTrue(saved.onDemand && saved.promoted)
    XCTAssertFalse(saved.streaming)
    XCTAssertFalse(try XCTUnwrap(saved.worker).isCancelled)
    XCTAssertTrue(downloads.matching(source: nil, media: "original") === saved)
    XCTAssertTrue(downloads.matching(source: saved.source.absoluteString, media: "") === saved)
    let temporary = PlaybackDownload(URL(string: "https://example.org/other.mp4")!, "Test", 0, "temporary")
    XCTAssertTrue(downloads.existing(key: saved.key, source: temporary.source, media: "") === saved)
    temporary.worker = Task { @MainActor in }
    downloads.preview = temporary
    downloads.discardPreview()
    XCTAssertTrue(try XCTUnwrap(temporary.worker).isCancelled)
    XCTAssertEqual(downloads.transfers.count, 1)
    XCTAssertTrue(downloads.remove(saved))
    XCTAssertFalse(downloads.remove(saved))
  }

  func testCancelledTicketDoesNotConsumeCapacity() async {
    var downloads = DownloadManager()
    let cancelled = PlaybackDownload(URL(string: "https://example.org/1.mp4")!, "Test", 0, "cancelled")
    cancelled.enqueue()
    cancelled.worker = Task { @MainActor in }
    cancelled.worker?.cancel()
    let next = PlaybackDownload(URL(string: "https://example.org/2.mp4")!, "Test", 0, "next")
    next.enqueue()
    downloads.add(cancelled)
    downloads.add(next)
    downloads.admit()
    XCTAssertTrue(cancelled.queued)
    XCTAssertFalse(next.queued)
  }

  func testQueueFillsVacanciesInOrder() async throws {
    let store = LibraryStore()
    let saved = UserDefaults.standard.object(forKey: "videoLimit")
    defer { UserDefaults.standard.set(saved, forKey: "videoLimit") }
    UserDefaults.standard.removeObject(forKey: "videoLimit")
    let videos = (0..<6).map { index in
      PlaybackDownload(URL(string: "https://example.org/\(index).mp4")!, "Test", 0, UUID().uuidString)
    }
    for video in videos { video.enqueue() }
    for video in videos { store.downloads.add(video) }
    store.downloads.admit()
    XCTAssertEqual(videos.map(\.queued), [false, false, false, true, true, true])
    videos[1].beginFinalization()
    XCTAssertFalse(store.downloads.hasRoom)
    videos[1].complete()
    XCTAssertTrue(videos[1].finalizing)
    store.downloads.admit()
    XCTAssertFalse(videos[3].queued)
    XCTAssertTrue(videos[4].queued)
    UserDefaults.standard.set(1, forKey: "videoLimit")
    store.downloads.admit()
    XCTAssertTrue(videos[4].queued)
    UserDefaults.standard.set(6, forKey: "videoLimit")
    store.downloads.admit()
    XCTAssertFalse(videos.contains(where: { $0.queued }))
  }

  func testDownloadsShareRequestSlots() async throws {
    let pool = VideoRequests()
    let budgets = (0..<6).map { _ in DownloadBudget(pool: pool) }
    var active = 0, peak = 0
    try await withThrowingTaskGroup(of: Void.self) { group in
      for budget in budgets {
        for _ in 0..<16 {
          group.addTask { @MainActor in
            try await budget.run {
              active += 1
              peak = max(peak, active)
              defer { active -= 1 }
              try await Task.sleep(for: .milliseconds(30))
            }
          }
        }
      }
      try await group.waitForAll()
    }
    XCTAssertEqual(peak, 28)
    XCTAssertEqual(active, 0)
  }

  func testPlaybackHasDedicatedSlotsDuringLiveResize() async throws {
    let pool = VideoRequests()
    XCTAssertEqual(VideoRequests.choices, [8, 16, 24, 32, 48, 64])
    XCTAssertEqual(VideoRequests.valid(0), 32)
    var downloads = 0, playback = 0
    func request(_ player: Bool) -> Task<Void, Never> {
      Task { @MainActor in
        try? await DownloadBudget(pool: pool).run(playback: player) {
          if player { playback += 1 } else { downloads += 1 }
          defer { if player { playback -= 1 } else { downloads -= 1 } }
          try await Task.sleep(for: .seconds(10))
        }
      }
    }
    func check(_ background: Int, _ foreground: Int) async throws {
      for _ in 0..<100 where downloads != background || playback != foreground {
        try await Task.sleep(for: .milliseconds(5))
      }
      XCTAssertEqual(downloads, background)
      XCTAssertEqual(playback, foreground)
    }
    let workers = (0..<60).map { _ in request(false) }
    try await check(28, 0)
    let players = (0..<5).map { _ in request(true) }
    try await check(28, 4)
    players[0].cancel()
    await players[0].value
    try await check(28, 4)
    pool.resize(64)
    try await check(60, 4)
    let queued = (0..<4).map { _ in request(false) }
    pool.resize(8)
    try await check(60, 4)
    // Let 57 admitted background requests leave without cancelling queued ones.
    for worker in workers.prefix(57) { worker.cancel() }
    try await check(4, 4)
    for task in workers + queued + players { task.cancel() }
    for task in workers + queued + players { await task.value }
    try await check(0, 0)
  }

  func testCancellingWaiterReturnsSlot() async throws {
    let slots = DownloadSlots(1)
    try await slots.run {
      let waiting = Task { try await slots.run { XCTFail("Cancelled request was started") } }
      await Task.yield()
      waiting.cancel()
      do {
        try await waiting.value
        XCTFail("Cancellation was ignored")
      } catch is CancellationError {}
    }
    let result = try await slots.run { 42 }
    XCTAssertEqual(result, 42)
  }

  func testBackoffAndRecovery() async throws {
    let budget = DownloadBudget()
    var tries = 0
    try await budget.run {
      tries += 1
      if tries == 1 { throw DownloadThrottle() }
    }
    XCTAssertEqual(tries, 2)
    XCTAssertTrue(budget.limited)
  }
}
