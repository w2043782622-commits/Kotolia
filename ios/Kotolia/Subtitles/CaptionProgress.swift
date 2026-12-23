import Foundation

/// Measure decoded windows by duration, independent of the user's seek position.
struct WindowCoverage: Equatable {
  let duration: Int
  let intervals: [Range<Int>]
  /// Windows that are still being worked on, or waiting for their turn.
  let open: [Range<Int>]
  var covered: Int { intervals.reduce(0) { $0 + $1.count } }

  init(windows: [Record], completed: Set<Int> = []) {
    let ranges = windows.compactMap { window -> Range<Int>? in
      let start = window.n("anchor"), end = window.n("end")
      return start >= 0 && end > start ? start..<end : nil
    }.sorted { $0.lowerBound < $1.lowerBound }
    duration = ranges.map(\.upperBound).max() ?? 0
    open = ranges.filter { !completed.contains($0.lowerBound) }
    var combined = [Range<Int>]()
    for range in ranges where completed.contains(range.lowerBound) {
      if let last = combined.last, last.upperBound >= range.lowerBound {
        combined[combined.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
      } else {
        combined.append(range)
      }
    }
    intervals = combined
  }

  /// Finished windows count whole. An open one counts up to the last line written in it.
  func heard(in rows: [Record]) -> Int {
    guard !open.isEmpty, !rows.isEmpty else { return covered }
    let partial = open.reduce(0) { sum, window in
      let last = rows.reduce(window.lowerBound) { end, row in
        window.contains(row.n("start")) ? max(end, min(window.upperBound, row.n("end"))) : end
      }
      return sum + last - window.lowerBound
    }
    return min(duration, covered + partial)
  }
}

/// Listening and translating run side by side: how much was heard, and how much of that can already be read.
struct CaptionLayers: Equatable {
  var heard: Int
  var duration: Int
  var translated = 0
  var required = 0

  var translating: Bool { required > 0 }
  var listening: Bool { heard < duration }
  var heardShare: Double { duration > 0 ? min(1, Double(heard) / Double(duration)) : 0 }
  var translatedShare: Double { translating ? heardShare * min(1, Double(translated) / Double(required)) : heardShare }
}

struct CaptionProgress: Equatable {
  var phase = ""
  var processed = 0
  var duration = 0
  var required = 0
  var translated = 0
  var coverage: WindowCoverage?
  var streaming = false
  /// The version on screen before this work began. Its lines say nothing about the new one.
  var before = ""

  mutating func observe(_ status: Record) {
    guard status.n("running") == 1 else { return }
    if !status.s("phase").isEmpty { phase = status.s("phase") }
    processed = status.n("processedMs")
    duration = status.n("totalMs")
    if status.n("required") > 0 {
      required = status.n("required")
      translated = status.n("translated")
    }
  }

  mutating func finishSource() {
    // Remaining cloud work has its own denominator, independent of ASR coverage.
    phase = "translate"
    streaming = false
    coverage = nil
    processed = 0
    duration = 0
  }

  var fraction: Double? {
    if let coverage, coverage.duration > 0 { return min(1, Double(coverage.covered) / Double(coverage.duration)) }
    if !streaming && required > 0 { return min(1, Double(translated) / Double(required)) }
    if !streaming && duration > 0 { return min(1, Double(processed) / Double(duration)) }
    return nil
  }

  func layers(studio: Record) -> CaptionLayers? {
    guard let coverage, coverage.duration > 0 else { return nil }
    if !before.isEmpty && studio.s("run") == before { return CaptionLayers(heard: coverage.covered, duration: coverage.duration) }
    let own = required > 0
    let counts = own || !studio.s("translation").isEmpty
    return CaptionLayers(heard: coverage.heard(in: studio.list("rows")), duration: coverage.duration,
      translated: counts ? (own ? translated : studio.n("translated")) : 0,
      required: counts ? (own ? required : studio.n("required")) : 0)
  }

  func summary(studio: Record, fallback: String) -> String {
    if let layers = layers(studio: studio), phase == "recognize" || phase == "translate" {
      if !layers.listening && layers.translated < layers.required { return AppLanguage.text("Translating…") }
      return AppLanguage.text(layers.translating ? "Listening and translating" : "Transcribing…") + " "
        + timeLabel(layers.heard) + " / " + timeLabel(layers.duration)
    }
    let label: String
    switch phase {
    case "speakers": label = AppLanguage.text("Detecting overlapping speech…")
    case "separate": label = AppLanguage.text("Separating voices")
    case "translate": label = AppLanguage.text("Translating…")
    case "recognize": label = AppLanguage.text("Transcribing…")
    default: label = fallback
    }
    let count = required > 0 ? required : studio.n("required")
    let done = required > 0 ? translated : studio.n("translated")
    if !streaming && count > 0 && phase == "translate" {
      return label + " " + Self.lineCount(done, count)
    }
    if let coverage, coverage.duration > 0 {
      return label + " " + timeLabel(coverage.covered) + " / " + timeLabel(coverage.duration)
    }
    if !streaming && duration > 0 {
      return label + " " + timeLabel(processed) + " / " + timeLabel(duration)
    }
    if streaming && !studio.list("rows").isEmpty {
      return label + " " + String(format: AppLanguage.text("%@ lines"), String(studio.list("rows").count))
    }
    return label
  }

  static func lineCount(_ done: Int, _ count: Int) -> String {
    String(format: AppLanguage.text("%@ of %@ lines"), String(done), String(count))
  }
}
