import XCTest
@testable import Kotolia

@MainActor
final class CaptionSourceTests: XCTestCase {
  private final class Input: CaptionInput {
    var captionEndpoint: String? = ""
    let webLive = false
    let playbackDuration = 30_000
    var duration = 30
    var yields = 0
    var files = [URL]()
    func yieldCaptionTraffic() async throws { yields += 1 }
    func readCaptionPlaylist(_ source: URL, to file: URL) async throws -> URL {
      let text = "#EXTM3U\n#EXTINF:\(duration),\nsegment.ts\n#EXT-X-ENDLIST\n"
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try text.write(to: file, atomically: true, encoding: .utf8)
      files.append(file)
      return source
    }
    func cachedPart(_ address: URL, source: String) -> URL? { nil }
    func cachedVideo(_ url: URL, validator: String, length: Int, start: Int, count: Int) async -> URL? { nil }
    func cleanDownload(_ key: String) {
      for file in Set(files) where file.lastPathComponent == key + ".m3u8" {
        try? FileManager.default.removeItem(at: file)
      }
    }
  }

  func testLocalFileKeepsSizeAndModificationDateInTheRangePlan() async throws {
    let access = Input()
    let relative = "incoming/" + UUID().uuidString + ".mp4"
    let file = Core.root.appending(path: relative)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: file) }
    let media = MediaRecord(row: ["id": "local", "path": relative])
    let source = try CaptionSource(access: access, media: media, local: true, position: 0, capture: nil)
    defer { source.close() }
    var fingerprints = Set<String>()
    var byteCount = 0
    for (timestamp, length) in [(1_700_000_000, 256), (1_700_000_001, 256), (1_700_000_001, 512)] {
      if length != byteCount {
        try Data(repeating: 0, count: length).write(to: file)
        byteCount = length
      }
      let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
      try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
      let prepared = try await source.prepare("")
      let expected = try await Core.call("rangePlan", [
        "duration": 30_000, "length": length, "validator": date.timeIntervalSince1970,
      ])
      XCTAssertEqual(prepared.fingerprint, expected.s("fingerprint"))
      XCTAssertEqual(prepared.plan.length, length)
      XCTAssertEqual(prepared.plan.ends, [30_000])
      fingerprints.insert(prepared.fingerprint)
    }
    XCTAssertEqual(fingerprints.count, 3)
    XCTAssertTrue(access.files.isEmpty)
    XCTAssertEqual(access.yields, 0)
  }

  func testPreviewMayChangeLocationButNotTimeline() async throws {
    let access = Input()
    let media = MediaRecord(row: ["id": "movie", "url": "https://example.org/first.m3u8"])
    let source = try CaptionSource(access: access, media: media, local: false, position: 0, capture: nil)
    defer { source.close() }
    let initial = try await source.prepare("")
    XCTAssertEqual(initial.plan.ends, [30_000])
    XCTAssertEqual(access.yields, 1)
    XCTAssertFalse(initial.preview)
    access.captionEndpoint = "https://example.org/next.m3u8"
    XCTAssertTrue(source.changed)
    try await source.reconnect(initial.plan)
    XCTAssertFalse(source.changed)
    try await source.yieldToPlayer()
    XCTAssertEqual(access.yields, 1)
    access.captionEndpoint = ""
    access.duration += 1
    do {
      try await source.reconnect(initial.plan)
      XCTFail("Different timeline accepted")
    } catch is Problem {}
    XCTAssertTrue(source.changed)
    XCTAssertEqual(access.files.count, 3)
  }
}
