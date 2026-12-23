import Foundation

extension PlaybackDownload {
  /// Workers own separate files. Only the coordinator acknowledges completed ranges.
  func fetchRanges(_ runtime: any DownloadRuntime, length: Int, parallel: Bool,
                   fetch: @escaping @MainActor (Int, Int, URL) async throws -> Void) async throws {
    let staging = file.appendingPathExtension(parallel ? "blocks" : "block")
    if parallel {
      try await Task.detached { try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true) }.value
    }
    func clean() async {
      await Task.detached { try? FileManager.default.removeItem(at: staging) }.value
    }
    do {
      try await withThrowingTaskGroup(of: Int.self) { group in
        var done = -1
        while true {
          let plan = try await next(done, parallel: parallel)
          bytes = plan.n("cached")
          for (slot, index) in (plan["jobs"] as? [Int] ?? []).enumerated() {
            let playback = streaming || slot < plan.n("playbackCount")
            let start = index * 1048576, count = min(length - start, 1048576)
            let chunk = parallel ? staging.appendingPathComponent(String(index)) : staging
            group.addTask { @MainActor in
              if !playback { try await runtime.playbackTraffic.yieldToPlayer(download: true) }
              try await self.budget.run(playback: playback) { try await fetch(start, count, chunk) }
              return index
            }
          }
          guard let index = try await group.next() else { break }
          done = index
        }
        guard bytes == length else { throw Problem(AppLanguage.text("Incomplete download")) }
      }
    } catch {
      await clean()
      throw error
    }
    await clean()
  }
}
