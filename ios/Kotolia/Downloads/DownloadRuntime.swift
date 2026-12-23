import Foundation

/// Only the handoff adapter can select a library item. A transfer never owns the selection.
@MainActor
protocol DownloadRuntime: AnyObject {
  var cacheToken: String? { get }
  var pendingPlayback: String? { get set }
  var playbackTraffic: PlaybackTraffic { get }
  func attachPreview(_ session: PlaybackDownload)
  func finishCacheWait(_ token: String)
  func playWhenDownloaded()
  func launch(_ work: @escaping () async throws -> Void)
  func show(_ session: PlaybackDownload) async throws
  func transferFile(_ session: PlaybackDownload) async throws
}

extension DownloadHost {
  var cacheToken: String? { selectedMedia?.cacheToken }
  func playWhenDownloaded() { note = AppLanguage.text("This video can play once the download finishes.") }

  func transferFile(_ session: PlaybackDownload) async throws {
    try await transfer(session.source, to: session.file, video: session)
  }

  func show(_ session: PlaybackDownload) async throws {
    guard pendingPlayback == session.token, transfers.contains(where: { $0 === session }) else { return }
    if let selected = selectedMedia, selected.preview == session.endpoint {
      pendingPlayback = nil
      if selected.inlineCaptions { select(selected.forPlayer().row) }
      return
    }
    if session.mediaID.isEmpty {
      session.mediaID = try await Core.call(.addPlayable(url: session.source.absoluteString, title: session.title)).identifier
    }
    try await reload()
    guard pendingPlayback == session.token, transfers.contains(where: { $0 === session }) else { return }
    guard var item = playableMedia.first(where: { $0.identifier == session.mediaID }) else {
      throw Problem(AppLanguage.text("Video not found"))
    }
    if item.s("kind") == "online_stream" { item["preview"] = session.endpoint }
    if id == session.mediaID { item["position"] = playbackMs }
    else if session.requestedStart > 0 { item["position"] = session.requestedStart }
    else if session.position > 0 && item.n("position") == 0 { item["position"] = session.position }
    select(item)
  }
}
