import Foundation

/// Measure decoded windows by duration, independent of the user's seek position.
struct WindowCoverage: Equatable {
  let duration: Int
  let open: [Range<Int>]
  let covered: Int

  /// The validated VOD plan is sorted once. Reuse its ranges across progress updates.
  init(ranges: [Range<Int>], completed: Set<Int>) {
    var pending = [Range<Int>]()
    var total = 0, last = 0, duration = 0
    for range in ranges {
      duration = max(duration, range.upperBound)
      if completed.contains(range.lowerBound) {
        total += max(0, range.upperBound - max(range.lowerBound, last))
        last = max(last, range.upperBound)
      } else {
        pending.append(range)
      }
    }
    self.duration = duration
    covered = total
    open = pending
  }

  /// A partial window counts only through its last committed line, even after a seek.
  func heard(in rows: [SubtitleCue]) -> Int {
    guard !open.isEmpty, !rows.isEmpty else { return covered }
    var partial = Array(repeating: 0, count: open.count)
    var index = 0
    for row in rows {
      let start = row.startMs
      if index > 0, start < open[index - 1].upperBound { index = 0 }
      while index < open.count, open[index].upperBound <= start { index += 1 }
      guard index < open.count, open[index].contains(start) else { continue }
      let range = open[index]
      partial[index] = max(partial[index], min(range.upperBound, row.endMs) - range.lowerBound)
    }
    return min(duration, covered + partial.reduce(0, +))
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

  func layers(studio: SubtitleSnapshot) -> CaptionLayers? {
    guard let coverage, coverage.duration > 0 else { return nil }
    if !before.isEmpty && studio.version.run == before { return CaptionLayers(heard: coverage.covered, duration: coverage.duration) }
    let own = required > 0
    let counts = own || !studio.version.translation.isEmpty
    return CaptionLayers(heard: coverage.heard(in: studio.timeline.rows), duration: coverage.duration,
      translated: counts ? (own ? translated : studio.translatedCount) : 0,
      required: counts ? (own ? required : studio.requiredCount) : 0)
  }

  func summary(studio: SubtitleSnapshot, fallback: String) -> String {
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
    let count = required > 0 ? required : studio.requiredCount
    let done = required > 0 ? translated : studio.translatedCount
    if !streaming && count > 0 && phase == "translate" {
      return label + " " + Self.lineCount(done, count)
    }
    if let coverage, coverage.duration > 0 {
      return label + " " + timeLabel(coverage.covered) + " / " + timeLabel(coverage.duration)
    }
    if !streaming && duration > 0 {
      return label + " " + timeLabel(processed) + " / " + timeLabel(duration)
    }
    if streaming && !studio.timeline.rows.isEmpty {
      return label + " " + String(format: AppLanguage.text("%@ lines"), String(studio.timeline.rows.count))
    }
    return label
  }

  static func lineCount(_ done: Int, _ count: Int) -> String {
    String(format: AppLanguage.text("%@ of %@ lines"), String(done), String(count))
  }
}
