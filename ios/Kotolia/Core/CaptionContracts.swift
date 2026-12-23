import Foundation

enum SuggestedAction: String { case watch, translate, none, unknown }

struct SubtitleTrack {
  let index: Int?
  let language: String
  let url: String
  let picture: Bool
  let forced: Bool

  init(_ row: Record) {
    index = row["index"] == nil ? nil : row.n("index")
    language = row.s("language")
    url = row.s("url")
    picture = row.n("picture") == 1
    forced = row.n("forced") == 1
  }

  var key: String { index.map(String.init) ?? language }
}

struct SubtitleRun {
  let id: String
  let name: String
  let trackKey: String
  let completedWatch: Bool
  var fromTrack: Bool { name == "Video subtitles" }

  init(_ row: Record) {
    id = row.identifier
    name = row.s("name")
    trackKey = row.s("track")
    completedWatch = row.n("watch") == 1 && row.s("status") == "done"
  }
}

struct TranslationVersion {
  let row: Record
  var identifier: String { row.identifier }
  var name: String { row.s("name") }
  var target: String { row.s("target_lang") }
  var style: String { row.s("prompt_style") }
  var contextLines: Int { row.n("contextLines") }
  var cloud: Bool { row.n("cloud") == 1 }
  var cpuFallback: Bool { row.n("cpuFallback") == 1 }
  var metal: Bool { row.n("metal") == 1 }
  var customPrompt: Bool { row.n("customPrompt") == 1 }
  var partial: Bool { row.s("status") == "partial" }
}

struct SubtitleVersion {
  private let view: Record
  let run: String
  let translation: String
  let edition: String
  let resumable: Bool

  init(_ view: Record) {
    self.view = view
    run = view.s("run")
    translation = view.s("translation")
    edition = view.s("edition")
    resumable = view.n("watch") == 1
  }

  var selectionGeneration: Int { view.n("selectionGeneration") }
  var watchLanguage: String { view.s("watchLanguage") }
  var playbackAction: SuggestedAction { SuggestedAction(rawValue: view.s("playbackAction")) ?? .unknown }
  var watchSplit: Bool { view.n("watchSplit") == 1 }
  var translationPaused: Bool { view.n("translationPaused") != 0 }
  var pendingTranslation: Bool {
    view.n("watch") == 0 && !translationPaused && view.n("needsTranslation") == 1
  }
  var recognizedWindows: [Record] { view.list("recognizedWindows") }
  var translations: [TranslationVersion] { view.list("versions").map(TranslationVersion.init) }
  var selectedStyle: String? { translations.first { $0.identifier == translation }?.style }

  func resumeRun(fresh: Bool) -> String { resumable && !fresh ? run : "" }
}

/// A VOD interval is half open. Segment URLs remain in the original platform record.
struct CaptionWindow {
  let start: Int
  let end: Int
  let row: Record

  init?(_ row: Record) {
    guard let start = row["anchor"] as? Int, let end = row["end"] as? Int,
          start >= 0, end > start else { return nil }
    self.start = start
    self.end = end
    self.row = row
  }

  func contains(_ ms: Int) -> Bool { ms >= start && ms < end }
}

struct WindowResult {
  let row: Record
  let deferred: Bool
  let completed: [Int]

  init(row: Record) {
    self.row = row
    deferred = row.n("deferred") == 1
    // A missing anchor must never be mistaken for the first window.
    completed = row.list("completed").compactMap { entry in
      guard let anchor = entry["anchor"] as? Int, anchor >= 0 else { return nil }
      return anchor
    }
  }
}

struct CaptionRequest {
  let mediaID: String
  let local: Bool
  let format, model, vad, edition: String
  let overlap, pipeline, automatic, foreignOnly: Bool
  let language, target, style: String
  let localTranslation: Bool
  let llm, backend, prompt: String
  let context: Int
  let fingerprint: String
  let windowCount: Int
  let fromStream: Bool
  let rangeLength: Int
  let regenerate: Record?

  var operation: String { local ? "watch" : "listen" }

  func arguments(session: String, priority: Int, anchor: Int, end: Int, nextEnd: Int, deferPast: Bool,
                 preview: Bool, windowEnds: [Int]) -> Record {
    var args: Record = [
      "id": mediaID, "session": session, "position": priority, "deferPast": deferPast,
      "format": format, "anchor": anchor, "model": model, "vad": vad,
      "overlapOnly": windowCount > 0 && overlap, "pipeline": pipeline,
      "edition": edition, "nextWindowEnd": nextEnd, "llm": localTranslation ? llm : "",
      "style": style, "foreignOnly": foreignOnly, "explicit": !automatic && localTranslation,
      "vodKey": fingerprint, "preview": preview, "windowCount": windowCount,
      "windowEnd": end, "windowEnds": windowEnds, "fromStream": fromStream,
      "rangeLength": rangeLength, "contextLines": localTranslation ? context : 0,
      "translationBackend": localTranslation ? backend : "cpu",
      "translationPrompt": localTranslation ? prompt : "", "language": language, "target": target,
    ]
    if let regenerate { args["regenerate"] = regenerate }
    return args
  }
}
