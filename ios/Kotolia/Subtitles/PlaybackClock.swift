import Foundation

/// Keep high-frequency samples off the observable library state.
struct PlaybackClock {
  private(set) var position = 0
  var duration = 0
  private var lastSample: TimeInterval?
  private var recorded = false
  private var translation = ""
  private var lastPriority = 0
  private var revision = 0

  mutating func select(start: Int, length: Int) {
    recorded = false
    lastSample = nil
    position = start
    duration = length
  }

  mutating func recordOnce() -> Bool {
    guard !recorded else { return false }
    recorded = true
    return true
  }

  func captionPosition(offset: Int) -> Int { max(0, position - offset) }

  mutating func sample(_ ms: Int, now: TimeInterval) -> Bool {
    let elapsed = Int((now - (lastSample ?? now)) * 1000)
    let seek = CaptionScheduling.isSeek(from: position, to: ms, elapsedMs: elapsed)
    lastSample = now
    position = max(0, ms)
    return seek
  }

  mutating func follow(_ session: String, at: Int) -> (String, Int) {
    translation = session
    lastPriority = at
    return (session, at)
  }

  mutating func stopFollowing() { translation = "" }

  mutating func priority(_ position: Int, seek: Bool) -> (session: String, revision: Int)? {
    guard !translation.isEmpty, seek || position < lastPriority || position - lastPriority >= 250 else { return nil }
    lastPriority = position
    revision += 1
    return (translation, revision)
  }
}
