import Foundation

/// Expire stale player samples and allow progress on players with a short buffer cap.
@MainActor
final class PlaybackTraffic {
  private var until: TimeInterval = 0
  private var permitCaptionsUntil: TimeInterval = 0
  private var feedingPlayer = false

  var lowBuffer: Bool { ProcessInfo.processInfo.systemUptime < until }

  func update(_ low: Bool, feedingPlayer: Bool = false) {
    self.feedingPlayer = feedingPlayer
    until = low ? ProcessInfo.processInfo.systemUptime + 1.8 : 0
  }

  func yieldToPlayer(download: Bool = false) async throws {
    let now = ProcessInfo.processInfo.systemUptime
    if !download && now < permitCaptionsUntil { try Task.checkCancellation(); return }
    let deadline = now + 4
    while ProcessInfo.processInfo.systemUptime < min(until, deadline) {
      if download && feedingPlayer { break }
      try await Task.sleep(for: .milliseconds(150))
    }
    if !download && ProcessInfo.processInfo.systemUptime >= deadline { permitCaptionsUntil = deadline + 1 }
    try Task.checkCancellation()
  }
}
