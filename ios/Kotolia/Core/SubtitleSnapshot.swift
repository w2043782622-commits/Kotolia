import Foundation

/// A source run has immutable cue times. New recognition appends rows, while
/// timing edits create a new run. Translation updates reuse the existing index.
struct SubtitleSnapshot {
  struct Reference: Sendable {
    let run: String
    let timing: CueTiming
    let digest: Data?
  }

  var isLoaded: Bool { studio["rows"] != nil }
  var offsetMs: Int { studio.n("offset") }
  var translatedCount: Int { studio.n("translated") }
  var requiredCount: Int { studio.n("required") }
  var recognizedMs: Int { studio.n("recognizedMs") }
  var plannedMs: Int { studio.n("plannedMs") }
  var runs: [SubtitleRun] { studio.list("runs").map(SubtitleRun.init) }
  var captionRanges: [Record] { studio.list("captionRanges") }
  var heardNothing: Bool {
    timeline.rows.isEmpty && runs.first { $0.id == version.run }?.completedWatch == true
  }
  let version: SubtitleVersion
  private let studio: Record
  let timeline: SubtitleTimeline
  let reference: Reference

  init(_ studio: Record = [:], digest: Data? = nil, previous: Reference? = nil) {
    let rows = studio.list("rows")
    // Bridge Foundation's nested dictionaries once, outside the player clock.
    // Preserve a missing rows key until the first actual snapshot arrives.
    var normalized = studio
    if normalized["rows"] != nil { normalized["rows"] = rows }
    self.studio = normalized
    version = SubtitleVersion(normalized)
    let run = version.run
    let reusable = !run.isEmpty && previous?.run == run && previous?.timing.count == rows.count
    let timing = reusable ? previous?.timing : nil
    timeline = SubtitleTimeline(rows, reusing: timing)
    reference = Reference(run: run, timing: timeline.timing, digest: digest)
  }

  static func perform(_ op: String, _ args: Record) async throws -> Self {
    Self(try await Core.call(op, args))
  }

  static func poll(_ id: String, previous: Reference) async throws -> Self? {
    guard let (view, digest) = try await Core.changedStudio(id, since: previous.digest) else { return nil }
    return Self(view, digest: digest, previous: previous)
  }
}
