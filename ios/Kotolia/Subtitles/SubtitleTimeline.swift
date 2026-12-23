import Foundation

struct CueSelection: Equatable {
  let active: [Int]
  let location: Int?
}

/// Rows arrive in start-time order. Prefix maxima bound the search even for long
/// subtitles spanning many later cues. All row indices are local to this snapshot.
struct CueTiming: Sendable {
  let count: Int
  private let starts: [Int]
  private let ends: [Int]
  private let furthestEnd: [Int]

  init(_ rows: [Record]) {
    count = rows.count
    starts = rows.map { $0.n("start") }
    ends = rows.map { $0.n("end") }
    var latest = 0
    furthestEnd = ends.map {
      latest = max(latest, $0)
      return latest
    }
  }

  func selection(at time: Int) -> CueSelection {
    var low = 0
    var high = count
    while low < high {
      let mid = (low + high) / 2
      if starts[mid] <= time { low = mid + 1 } else { high = mid }
    }
    var playing: [Int] = []
    var i = low
    while i > 0 && furthestEnd[i - 1] > time {
      i -= 1
      if ends[i] > time { playing.append(i) }
    }
    let active = Array(playing.reversed())
    let next = low < count ? low : (0..<count).last
    return CueSelection(active: active, location: active.first ?? next)
  }
}

final class SubtitleTimeline {
  let rows: [Record]
  let timing: CueTiming
  private var search: (String, [Record])?
  /// The file itself is bilingual, without any translation made here.
  private(set) lazy var dual = CueText.carriesTwoLanguages(rows)
  private(set) lazy var bilingual = dual || rows.contains { !$0.s("translation").isEmpty }
  /// Lines where somebody else starts to speak. Names only help there, and only in a conversation.
  private(set) lazy var turns: Set<Int> = {
    guard Set(rows.map { $0.s("speaker") }).count > 1 else { return [] }
    return Set(rows.indices.filter { $0 == 0 || rows[$0].s("speaker") != rows[$0 - 1].s("speaker") }.map { rows[$0].cueID })
  }()

  init(_ rows: [Record], reusing timing: CueTiming? = nil) {
    self.rows = rows
    self.timing = timing ?? CueTiming(rows)
  }

  func selection(at time: Int) -> CueSelection { timing.selection(at: time) }

  func filtered(by query: String) -> [Record] {
    if query.isEmpty { return rows }
    if let (last, filtered) = search, last == query { return filtered }
    let filtered = rows.filter {
      $0.s("text").localizedCaseInsensitiveContains(query)
        || $0.s("translation").localizedCaseInsensitiveContains(query)
    }
    search = (query, filtered)
    return filtered
  }

  /// At most two people can be read at once.
  func captions(_ active: [Int], mode: String) -> [CaptionLine] {
    active.prefix(2).flatMap { rows[$0].cueText(dual: dual).lines(mode) }
  }

  static func text(_ row: Record, mode: String) -> String {
    row.cueText(dual: false).lines(mode).map(\.text).joined(separator: "\n")
  }
}

extension Dictionary where Key == String, Value == Any {
  var cueID: Int { n("id") }
}
