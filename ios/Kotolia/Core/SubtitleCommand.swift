import Foundation

/// Loading and selecting share a wire operation. Only selection sends a run to persist.
enum SubtitleCommand {
  case load
  case select(run: String, translation: String? = nil)
  case save(rows: [SubtitleCue], offset: Int)
  case importText(String)
  case offset(run: String, milliseconds: Int)
  case clearCue(Int)
  case undoCue(Int)
  case clearTranslation
  case deleteTranslation(String)
  case deleteRun(String)

  enum Intent { case load, select, importText, edit }

  var intent: Intent {
    switch self {
    case .load: return .load
    case .select: return .select
    case .importText: return .importText
    default: return .edit
    }
  }

  var request: (op: String, args: Record) {
    switch self {
    case .load: return ("studio", [:])
    case let .select(run, translation):
      var args: Record = ["run": run]
      if let translation { args["translation"] = translation }
      return ("studio", args)
    case let .save(rows, offset): return ("save", ["rows": rows.map(\.record), "offset": offset])
    case let .importText(content): return ("import", ["content": content])
    case let .offset(run, ms): return ("offset", ["run": run, "offset": ms])
    case let .clearCue(id): return ("clearCueTranslation", ["cue": id])
    case let .undoCue(id): return ("undoCueTranslation", ["cue": id])
    case .clearTranslation: return ("clearTranslation", [:])
    case let .deleteTranslation(id): return ("deleteTranslation", ["translation": id])
    case let .deleteRun(id): return ("deleteRun", ["run": id])
    }
  }
}

/// Keep all core metadata intact when an edit changes just a subset of the fields.
struct SubtitleCue: Equatable {
  let record: Record

  var cueID: Int { record.n("id") }
  var startMs: Int { record.n("start") }
  var endMs: Int { record.n("end") }
  var text: String { record.s("text") }
  var translation: String { record.s("translation") }
  var speaker: String { record.s("speaker") }
  var overlap: Bool { record.n("overlap") == 1 }
  var canUndo: Bool { record.n("canUndo") == 1 }
  var edited: Bool { record.n("edited") == 1 }

  static func == (lhs: Self, rhs: Self) -> Bool {
    (lhs.record as NSDictionary).isEqual(to: rhs.record)
  }

  static func draft(at position: Int) -> Self {
    let start = max(0, position)
    return Self(record: ["start": start, "end": start + 2500])
  }

  func renamed(_ speaker: String) -> Self {
    var updated = record
    updated["speaker"] = speaker
    return Self(record: updated)
  }

  func editedRow(text: String, translation: String, speaker: String, start: Int, end: Int) -> Self {
    var updated = record
    let sourceChanged = text != self.text
    let edited = translation != self.translation
    updated["text"] = text
    updated["translation"] = sourceChanged && !edited ? "" : translation
    updated["speaker"] = speaker
    updated["start"] = start
    updated["end"] = end
    if sourceChanged { updated.removeValue(forKey: "lang") }
    if edited { updated["edited"] = 1 }
    return Self(record: updated)
  }
}
