import Foundation

extension PlaybackClock {
  /// Position is already on the subtitle timeline. Capture the attempt before launching any I/O.
  @MainActor
  mutating func syncCaptions(seek: Bool, position: Int, attempt: WindowAttempt?,
                             launch: (@escaping () async throws -> Void) -> Void) {
    if seek, let attempt, attempt.interrupt(at: position) {
      let token = attempt.token
      Task { _ = try? await Core.call("interruptWindow", ["session": token]) }
    }
    guard let priority = priority(position, seek: seek) else { return }
    let args: Record = ["session": priority.session, "position": position, "revision": priority.revision]
    launch { _ = try await Core.call("translationPosition", args) }
  }
}
