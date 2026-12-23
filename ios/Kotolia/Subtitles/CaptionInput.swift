import Foundation

/// The audio source may read playback state, borrow cached data and yield bandwidth.
/// It cannot select media or publish task, download or subtitle state.
@MainActor
protocol CaptionInput: AnyObject {
  var captionEndpoint: String? { get }
  var webLive: Bool { get }
  var playbackDuration: Int { get }
  func yieldCaptionTraffic() async throws
  func readCaptionPlaylist(_ source: URL, to file: URL) async throws -> URL
  func cachedPart(_ address: URL, source: String) -> URL?
  func cachedVideo(_ url: URL, validator: String, length: Int, start: Int, count: Int) async -> URL?
  func cleanDownload(_ key: String)
}

extension CaptionHost {
  func setAttempt(_ attempt: WindowAttempt?) { captionTask.attempt = attempt }
  func setCoverage(_ coverage: WindowCoverage) { captionProgress.coverage = coverage }

  var captionEndpoint: String? { selectedMedia?.preview }

  func yieldCaptionTraffic() async throws {
    try await playbackTraffic.yieldToPlayer()
  }

  func readCaptionPlaylist(_ source: URL, to file: URL) async throws -> URL {
    try await transfer(source, to: file, limit: 8 * 1024 * 1024)
  }
}
