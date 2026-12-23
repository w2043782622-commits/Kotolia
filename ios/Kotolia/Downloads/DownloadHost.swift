import Foundation

/// The library and player as seen by a transfer. The queue itself stays in DownloadManager.
@MainActor
protocol DownloadHost: LibraryAccess, DownloadRuntime {
  var downloads: DownloadManager { get set }
  var modelManager: ModelManager { get set }
  var tasks: TaskCoordinator { get set }
  var id: String { get }
  var selectedMedia: MediaRecord? { get }
  var playbackMs: Int { get }
  func select(_ source: Record, original: OriginalVideo?)
  func close()
  func detachPreview(_ session: PlaybackDownload)
  /// Cached ranges live in the transfer, so the player timeline needs a redraw when they grow.
  func refreshSaving()
}

extension DownloadHost {
  var manager: FileManager { .default }
  var progress: Double {
    get { tasks.progress }
    set { tasks.progress = newValue }
  }
  var packDownload: PackDownload? { modelManager.download }
  var playbackTraffic: PlaybackTraffic { downloads.traffic }
  var streamCache: PlaybackDownload? { downloads.preview }
  var transfers: [PlaybackDownload] { downloads.transfers }
  var pendingPlayback: String? {
    get { downloads.pendingPlayback }
    set { downloads.pendingPlayback = newValue }
  }
  var saving: PlaybackDownload? { downloads.matching(source: selectedMedia?.url, media: id) }
  var downloadPercent: Int { saving?.percent ?? 0 }
  var canDownload: Bool { downloads.hasRoom }

  func select(_ source: Record) { select(source, original: nil) }
}
