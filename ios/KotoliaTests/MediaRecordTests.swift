import XCTest
@testable import Kotolia

final class MediaRecordTests: XCTestCase {
  func testLibrarySnapshotKeepsDownloadCountersAndIndependentPageLists() {
    let state = LibrarySnapshot([
      "tasks": [["downloaded_bytes": 5_000_000_000, "status": "failed"]],
      "bookmarks": [["url": "https://example.org"]],
    ])
    XCTAssertEqual(state.downloads.first?.failed, true)
    XCTAssertEqual(state.downloads.first?.bytes, 5_000_000_000)
    XCTAssertEqual(state.bookmarks.first?.url, "https://example.org")
    XCTAssertTrue(state.history.isEmpty)
  }

  func testPlayerHandoffAndLateCacheCallbacks() {
    let page = MediaRecord(row: ["tracks": 2, "webCaptionSource": "page", "extra": 9]).waitingFor("new")
    XCTAssertTrue(page.hasSubtitleVersions)
    XCTAssertFalse(MediaRecord(row: [:]).hasSubtitleVersions)
    XCTAssertTrue(page.finishingWait("old").isWaitingForCache)
    XCTAssertTrue(page.forPlayer(position: 45).isWaitingForCache)
    let player = page.forPlayer(position: 45, endpoint: "preview")
    XCTAssertFalse(player.inlineCaptions)
    XCTAssertEqual(player.position, 45)
    XCTAssertEqual(player.detachingPreview("old", position: 55).playbackURL, "preview")
    XCTAssertFalse(player.isWaitingForCache)
    XCTAssertEqual(player.row.n("extra"), 9)
    XCTAssertTrue(page.inlineCaptions)
  }

  private let next = MediaRecord(row: ["id": "a"])
  private func source(_ fields: Record = [:]) -> MediaRecord {
    let stream: Record = ["id": "a", "kind": "online_stream", "url": "https://example.org/video.mp4"]
    return MediaRecord(row: stream.merging(fields) { _, value in value })
  }

  func testHistoryKeepsTheOriginalRowsAndLargeOrderingValues() {
    let recent: Record = ["id": "recent", "playedOrder": 4294967297, "hidden": 1, "extra": "keep"]
    let rows = MediaRecord.history([[:], ["id": "past", "playedOrder": 2], recent])
    XCTAssertEqual(rows.map(\.id), ["recent", "past"])
    XCTAssertEqual(rows.first?.row.s("extra"), "keep")
    XCTAssertEqual(rows.first?.hidden, true)
  }

  func testOnlyTheSameNonLiveTimelineCanContinueInTheNativePlayer() {
    XCTAssertTrue(next.continuesTimeline(from: source(), captionsActive: false))
    XCTAssertTrue(next.continuesTimeline(from: source(["kind": "local", "webCaptionSource": "page"]), captionsActive: false))
    XCTAssertFalse(next.continuesTimeline(from: next, captionsActive: false))
    XCTAssertTrue(next.continuesTimeline(from: next, captionsActive: true))
    XCTAssertFalse(next.continuesTimeline(from: nil, captionsActive: true))
    XCTAssertFalse(next.continuesTimeline(from: source(["id": "b"]), captionsActive: true))
    XCTAssertFalse(next.continuesTimeline(from: source(["webLive": true]), captionsActive: true))
    XCTAssertFalse(next.continuesTimeline(from: source(["browserMedia": true]), captionsActive: true))
    XCTAssertFalse(source(["webLive": true]).continuesTimeline(from: next, captionsActive: true))
    XCTAssertFalse(source(["webCaptionSource": "page"]).continuesTimeline(from: next, captionsActive: true))
    let empty = MediaRecord(row: [:])
    XCTAssertFalse(empty.continuesTimeline(from: empty, captionsActive: true))
  }

  func testNativePreviewAndCacheRetentionAreSeparateDecisions() throws {
    let url = try XCTUnwrap(URL(string: source().url))
    XCTAssertFalse(next.supportsPreview)
    XCTAssertTrue(source().supportsPreview)
    XCTAssertTrue(source(["webLive": true]).supportsPreview)
    XCTAssertTrue(source(["webCaptionSource": "page"]).supportsPreview)
    let live = source(["webLive": true, "webCaptionSource": "page"])
    XCTAssertFalse(live.supportsPreview)
    XCTAssertFalse(live.keepsPreview(url))
    let browser = source(["browserMedia": true])
    XCTAssertFalse(browser.supportsPreview)
    XCTAssertTrue(browser.keepsPreview(url))
    XCTAssertFalse(browser.keepsPreview(url.appendingPathComponent("other")))
  }
}
