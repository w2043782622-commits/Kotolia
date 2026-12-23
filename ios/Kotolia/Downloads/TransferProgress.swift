import Foundation

extension LibraryStore {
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
      try await Transfer(file, expected, limit) { [weak self] delta, bytes, total in
        Task { @MainActor in
          guard let self else { return }
          if let video {
            guard self.transfers.contains(where: { $0 === video }) else { return }
            video.received += delta
            if file == video.file {
              video.bytes = bytes
              video.total = total
            }
          } else if let packOffset {
            guard self.downloadingPack, self.packDownload?.verifying == false else { return }
            self.packDownload?.bytes = packOffset + bytes
            self.progress = self.packDownload?.fraction ?? 0
          } else if total > 0 { self.progress = Double(bytes) / Double(total) }
        }
      }.run(link, lowPriority: !forPlayer && video?.endpoint.isEmpty == true, reportThrottle: video != nil)
    }
    if let video { return try await video.budget.run(playback: forPlayer) { try await perform() } }
    return try await perform()
  }
}
