import Foundation

/// Read-only view of a selection. Keep the original record for platform and subtitle fields.
struct MediaRecord {
  let row: Record

  var title: String { row.s("title") }
  var position: Int { row.n("position") }
  var duration: Int { row.n("duration") }
  var playedOrder: Int { row.n("playedOrder") }
  var hidden: Bool { row.n("hidden") == 1 }
  var path: String { row.s("path") }
  var linkedSize: Int { row.n("size") }
  var fingerprint: String { row.s("fingerprint") }
  var original: OriginalVideo? { row["original"] as? OriginalVideo }
  var downloadedAt: Int { row.n("downloadedAt") }
  var downloaded: Bool { row.s("kind") == "downloaded" }
  var id: String { row.identifier }
  var url: String { row.s("url") }
  var episode: Int { row.n("episode") }
  var favorite: Bool { row.n("favorite") == 1 }
  // The media query counts saved transcription runs, not embedded tracks.
  var subtitleVersionCount: Int { row.n("tracks") }
  var hasSubtitleVersions: Bool { subtitleVersionCount > 0 }
  var isWaitingForCache: Bool { !cacheToken.isEmpty }
  var cacheToken: String { row.s("waitingForCache") }
  func usesPreview(_ endpoint: String) -> Bool { !endpoint.isEmpty && preview == endpoint }
  var preview: String { row.s("preview") }
  var webCaptionSource: String { row.s("webCaptionSource") }
  var inlineCaptions: Bool { !webCaptionSource.isEmpty }
  var playbackURL: String { preview.isEmpty ? url : preview }

  private func updating(_ change: (inout Record) -> Void) -> Self {
    var copy = row
    change(&copy)
    return Self(row: copy)
  }

  func waitingFor(_ token: String) -> Self {
    updating { $0["waitingForCache"] = token }
  }

  func finishingWait(_ token: String) -> Self {
    guard token == cacheToken else { return self }
    return updating { $0.removeValue(forKey: "waitingForCache") }
  }

  func withPreview(_ endpoint: String, live: Bool) -> Self {
    updating {
      $0["preview"] = endpoint
      $0.removeValue(forKey: "waitingForCache")
      // A growing HLS event can expose a finite duration in the web player.
      if live && inlineCaptions { $0["webLive"] = 1 }
    }
  }

  func detachingPreview(_ endpoint: String, position: Int) -> Self {
    guard usesPreview(endpoint) else { return self }
    return updating {
      $0["position"] = position
      $0.removeValue(forKey: "preview")
    }
  }

  func forPlayer(position: Int? = nil, endpoint: String = "") -> Self {
    updating {
      if let position { $0["position"] = position }
      $0.removeValue(forKey: "webCaptionSource")
      if !endpoint.isEmpty {
        $0["preview"] = endpoint
        $0.removeValue(forKey: "waitingForCache")
      }
    }
  }

  var stream: Bool { row.s("kind") == "online_stream" }
  var live: Bool { row.n("webLive") == 1 }
  var browserMedia: Bool { row.n("browserMedia") == 1 }

  static func history(_ rows: [Record]) -> [MediaRecord] {
    rows.map(MediaRecord.init).filter { $0.playedOrder > 0 }.sorted { $0.playedOrder > $1.playedOrder }
  }

  // A browser-owned source can keep a matching cache without opening a native endpoint.
  func keepsPreview(_ cachedURL: URL) -> Bool {
    cachedURL.absoluteString == url && stream && !(live && inlineCaptions)
  }

  var supportsPreview: Bool {
    !browserMedia && stream && (row.n("webLive") == 0 || !inlineCaptions)
  }

  func continuesTimeline(from current: MediaRecord?, captionsActive: Bool) -> Bool {
    guard !id.isEmpty, let current, current.id == id else { return false }
    guard !live, !current.live, !inlineCaptions, !current.browserMedia else { return false }
    return current.inlineCaptions || current.stream || captionsActive
  }
}
