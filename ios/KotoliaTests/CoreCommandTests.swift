import XCTest
@testable import Kotolia

final class CoreCommandTests: XCTestCase {
  private func check(_ command: CoreCommand, _ op: String, _ args: Record, line: UInt = #line) {
    XCTAssertEqual(command.op, op, line: line)
    XCTAssertEqual(command.args as NSDictionary, args as NSDictionary, line: line)
  }

  func testCommandsKeepTheWireContract() {
    check(.addPlayable(url: "u", title: "t"), "add", ["url": "u", "title": "t", "playOnly": true])
    check(.addDownload(url: "u", title: "t", path: "p", streamID: "s"), "add",
          ["url": "u", "title": "t", "path": "p", "preview": true, "streamId": "s"])
    check(.cancelDownload("d", url: "u"), "task", ["id": "d", "url": "u", "status": "canceled"])
    check(.saveBookmark(url: "u", title: "t"), "saveBookmark", ["url": "u", "title": "t"])
    check(.saveBookmark(url: "u", title: "t", folder: ""), "saveBookmark", ["url": "u", "title": "t", "folder": ""])
    check(.renameBookmarkFolder("f", title: "t"), "bookmarkFolder", ["id": "f", "title": "t"])
    check(.keepPlayback(days: 30), "historyPolicy", ["days": 30])
    check(.clearVisits, "clearHistory", [:])
  }

  func testSeriesCommandsSendOnlyTheFieldsTheyChange() {
    check(.createSeries(title: "t", folder: ""), "series", ["title": "t", "folder": ""])
    check(.createSeries(title: "t", folder: "f", first: "m", episode: 3), "series",
          ["title": "t", "folder": "f", "mediaIds": ["m"], "episode": 3])
    check(.seriesCover("s", episode: ""), "series", ["id": "s", "coverId": ""])
    check(.addEpisodes(["a", "b"], to: "s", from: 4), "seriesAdd", ["id": "s", "mediaIds": ["a", "b"], "episode": 4])
  }

  func testTracksKeepAnExplicitZeroGeneration() {
    check(.useEmbeddedTrack("m", index: 1, selection: .init(generation: 0)), "embeddedTracks",
          ["id": "m", "index": 1, "manualTrack": true, "selectionGeneration": 0])
    check(.useEmbeddedTrack("m", index: 1, selection: .automatic), "embeddedTracks",
          ["id": "m", "index": 1, "manualTrack": false])
  }
}
