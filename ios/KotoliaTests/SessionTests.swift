import XCTest
@testable import Kotolia

final class SessionTests: XCTestCase {
  func testZeroIndexAndNetworkLanguageResolveDifferentSavedRuns() {
    let tracks = [SubtitleTrack(["index": 0]), SubtitleTrack(["index": 1, "picture": 1]), SubtitleTrack(["language": "ja"])]
    let runs = ["0", "ja"].map { ["id": $0, "track": $0, "name": "Video subtitles"] }
    let snapshot = SubtitleSnapshot(["runs": runs, "run": "ja"])
    let sources = SubtitleSource.all(snapshot: snapshot, tracks: tracks, picture: nil)
    XCTAssertEqual(sources.map(\.run), ["0", nil, "ja"])
    XCTAssertEqual(sources.map(\.selected), [false, false, true])
    let picture = SubtitleSource.all(snapshot: snapshot, tracks: tracks, picture: "1")
    XCTAssertEqual(picture.map(\.selected), [false, true, false])
  }

  @MainActor func testLateTextTrackCannotUseAReselectedVideo() async throws {
    let url = try XCTUnwrap(URL(string: "https://example.org/track.m3u8"))
    let manifest = "#EXTM3U\n#EXTINF:5,\none.vtt\n#EXTINF:5,\ntwo.vtt\n#EXT-X-ENDLIST\n"
    let reads = SubtitleReads()
    for stop in [1, 2, 3, 0] {
      let revision = reads.invalidate()
      var requests = [String]()
      do {
        let rows = try await SourceTracks.textSegments(url, current: { revision == reads.revision }) { part in
          requests.append(part.lastPathComponent)
          await Task.yield()
          if requests.count == stop {
            reads.invalidate()
            reads.invalidate()
          }
          return part == url ? manifest : "WEBVTT\n"
        }
        XCTAssertEqual(stop, 0)
        XCTAssertEqual(requests, ["track.m3u8", "one.vtt", "two.vtt"])
        XCTAssertEqual(rows.map { $0.n("duration") }, [5_000, 5_000])
      } catch is CancellationError {
        XCTAssertNotEqual(stop, 0)
        XCTAssertEqual(requests.count, stop)
      }
    }
  }

  func testManualTrackSelectionPreservesZeroAndLargeGenerations() {
    let automatic = TrackSelection(generation: nil).args
    XCTAssertEqual(automatic["manualTrack"] as? Bool, false)
    XCTAssertNil(automatic["selectionGeneration"])
    for generation in [0, 4_294_967_297] {
      let request = TrackSelection(generation: generation).args
      XCTAssertEqual(request["manualTrack"] as? Bool, true)
      XCTAssertEqual(request["selectionGeneration"] as? Int, generation)
    }
  }

  func testSnapshotsDistinguishLoadingFromEmptyAndPreserveEditedRows() {
    let loading = SubtitleSnapshot(["run": "old"])
    XCTAssertFalse(loading.isLoaded)
    let empty = SubtitleSnapshot(["rows": [Record]()], previous: loading.reference)
    XCTAssertTrue(empty.isLoaded)
    XCTAssertNil(empty.timeline.selection(at: 100).location)
    let row: Record = ["id": 7, "start": 50, "end": 150, "text": "Manual", "edited": 1]
    let edited = SubtitleSnapshot(["run": "new", "rows": [row]], previous: empty.reference)
    XCTAssertEqual(edited.timeline.selection(at: 100).active, [0])
    XCTAssertEqual(edited.timeline.filtered(by: "Manual").first?.record.n("edited"), 1)
    XCTAssertFalse(loading.isLoaded)
  }

  func testClearingPicturesAndChangingMediaDropEphemeralCues() throws {
    var session = SubtitleSession()
    let picture: Record = ["start": 100, "end": 200]
    let token = try XCTUnwrap(session.reads.begin(confirmed: false))
    session.showPictures("bitmap", [picture])
    XCTAssertEqual(session.pictureCues.first?.n("start"), 100)
    session.clearPictures()
    XCTAssertTrue(session.pictureTrack.isEmpty && session.pictureCues.isEmpty)
    session.showPictures("bitmap", [picture])
    session.reset()
    XCTAssertFalse(session.reads.accepts(token))
    XCTAssertTrue(session.pictureTrack.isEmpty && session.pictureCues.isEmpty)
    XCTAssertFalse(session.snapshot.isLoaded)
  }

  func testConfirmedReadWinsAndReselectionInvalidatesBoth() throws {
    let reads = SubtitleReads()
    let poll = try XCTUnwrap(reads.begin(confirmed: false))
    XCTAssertNil(reads.begin(confirmed: false))
    let confirmation = try XCTUnwrap(reads.begin(confirmed: true))
    XCTAssertFalse(reads.accepts(poll))
    reads.finish(poll)
    XCTAssertTrue(reads.accepts(confirmation))
    reads.invalidate()
    reads.invalidate()
    let next = try XCTUnwrap(reads.begin(confirmed: false))
    XCTAssertFalse(reads.accepts(confirmation))
    reads.finish(confirmation)
    XCTAssertTrue(reads.accepts(next))
  }

  func testClockAppliesOffsetOnceAndThrottlesOnlyForwardSamples() {
    var clock = PlaybackClock()
    clock.select(start: 31000, length: 60000)
    XCTAssertTrue(clock.recordOnce())
    XCTAssertFalse(clock.recordOnce())
    XCTAssertEqual(clock.captionPosition(offset: 2000), 29000)
    XCTAssertEqual(clock.captionPosition(offset: -1000), 32000)
    _ = clock.follow("first", at: 29000)
    XCTAssertNil(clock.priority(29249, seek: false))
    XCTAssertEqual(clock.priority(29250, seek: false)?.revision, 1)
    XCTAssertEqual(clock.priority(29249, seek: false)?.revision, 2)
    XCTAssertTrue(clock.sample(900, now: 0.1))
    XCTAssertEqual(clock.captionPosition(offset: 2000), 0)
    XCTAssertEqual(clock.priority(0, seek: true)?.session, "first")
    clock.stopFollowing()
    XCTAssertNil(clock.priority(3000, seek: true))
    clock.select(start: 0, length: 12000)
    XCTAssertTrue(clock.recordOnce())
    XCTAssertEqual(clock.duration, 12000)
  }
}
