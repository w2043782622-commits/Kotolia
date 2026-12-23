import Foundation

struct CloudCue: Sendable, Equatable {
  let id: Int
  let start: Int
  let end: Int
  let text: String
  let previous: String

  init(_ row: Record) {
    id = row.n("cue")
    start = row.n("start")
    end = row.n("end")
    text = row.s("text")
    previous = row.s("previous")
  }
}

/// The C++ plan is in timeline order. Find the earliest pending active or
/// upcoming cue at each dispatch, then backfill skipped portions.
struct CloudQueue {
  private let cues: [CloudCue]
  private let furthestEnd: [Int]
  private var pending: IndexSet

  init(_ cues: [CloudCue]) {
    var seen: Set<Int> = []
    self.cues = cues.filter { $0.id > 0 && seen.insert($0.id).inserted }
    pending = IndexSet(integersIn: self.cues.indices)
    var latest = 0
    furthestEnd = self.cues.map {
      latest = max(latest, $0.end)
      return latest
    }
  }

  var count: Int { pending.count }

  mutating func next(at position: Int) -> CloudCue? {
    guard let first = pending.first else { return nil }
    var low = 0, high = cues.count
    while low < high {
      let mid = (low + high) / 2
      if furthestEnd[mid] <= position { low = mid + 1 } else { high = mid }
    }
    var index = pending.integerGreaterThanOrEqualTo(low)
    while let current = index, cues[current].end <= position {
      index = pending.integerGreaterThan(current)
    }
    let chosen = index ?? first
    pending.remove(chosen)
    return cues[chosen]
  }
}

enum CloudDispatcher {
  /// Child tasks own only immutable text inputs. Serialize accepted replies and
  /// priorities in the parent so overlapping cue IDs can never be interchanged.
  @MainActor
  static func dispatch(_ items: [CloudCue], concurrency: Int,
                       savedReplies: [Int: String] = [:],
                       shouldReplan: (Int) -> Bool = { _ in false },
                       didIssue: (Int) -> Void = { _ in },
                       position: () -> Int, send: @escaping @Sendable (CloudCue) async throws -> String,
                       commit: (Int, String) async throws -> Void) async throws {
    var pending = CloudQueue(items)
    try await withThrowingTaskGroup(of: (Int, String).self) { group in
      var active = 0
      var issued = 0
      var draining = false
      while active > 0 || pending.count > 0 {
        try Task.checkCancellation()
        // Finish already-billed work before replacing the core generation.
        draining = draining || shouldReplan(issued)
        if draining && active == 0 { break }
        while !draining && active < min(8, max(1, concurrency)), let cue = pending.next(at: position()) {
          let saved = savedReplies[cue.id]
          if saved == nil {
            didIssue(cue.id)
            issued += 1
          }
          group.addTask {
            try Task.checkCancellation()
            if let saved { return (cue.id, saved) }
            return (cue.id, try await send(cue))
          }
          active += 1
        }
        guard let reply = try await group.next() else { break }
        try Task.checkCancellation()
        try await commit(reply.0, reply.1)
        active -= 1
      }
    }
  }
}
