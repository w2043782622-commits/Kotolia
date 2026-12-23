import Foundation

extension DownloadHost {
  @discardableResult
  func transfer(_ link: URL, to file: URL, expected: Int = 0, limit: Int = .max, video: PlaybackDownload? = nil,
                packOffset: Int? = nil, playback: Bool = false) async throws -> URL
  {
    // Only background transfers should defer to the player. On-demand reads
    // are already serving a pending playback or caption request.
    let forPlayer = playback || video?.startingPlayback(self) == true
    if video != nil && !forPlayer { try await playbackTraffic.yieldToPlayer(download: true) }
    try Task.checkCancellation()
    func perform() async throws -> URL {
      let artifact = packOffset.map { _ in modelManager.beginTransfer() }
      let owner = tasks.owner
      return try await Transfer(file, expected, limit) { [weak self] delta, bytes, total in
        Task { @MainActor in
          guard let self else { return }
          if let video {
            guard self.transfers.contains(where: { $0 === video }) else { return }
            video.received += delta
            if file == video.file {
              video.bytes = bytes
              video.total = total
            }
          } else if self.tasks.owner === owner, let packOffset, let artifact {
            if let fraction = self.modelManager.received(packOffset + bytes, for: artifact) {
              self.progress = fraction
            }
          } else if self.tasks.owner === owner, total > 0 {
            self.progress = Double(bytes) / Double(total)
          }
        }
      }.run(link, lowPriority: !forPlayer && video?.endpoint.isEmpty == true, reportThrottle: video != nil)
    }
    if let video { return try await video.budget.run(playback: forPlayer) { try await perform() } }
    return try await perform()
  }
}
