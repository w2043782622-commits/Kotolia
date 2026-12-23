import Foundation

/// One library action for the shared core. Screens choose an action here and never spell its wire name.
/// Streaming, inference and cloud workers keep their own protocols beside their transport.
struct CoreCommand {
  let op: String
  let args: Record

  private init(_ op: String, _ args: Record = [:]) {
    self.op = op
    self.args = args
  }
}

// MARK: Library
extension CoreCommand {
  static let migrate = Self("migrate")
  static func state(preferCN: Bool) -> Self { Self("state", ["preferCN": preferCN]) }

  static func addFile(title: String, path: String) -> Self { Self("add", ["title": title, "path": path]) }
  static func addLink(url: String, title: String) -> Self { Self("add", ["url": url, "title": title]) }
  /// A page video or stream stays out of the library until it is saved.
  static func addPlayable(url: String, title: String) -> Self {
    Self("add", ["url": url, "title": title, "playOnly": true])
  }
  static func addPlayable(url: String, title: String, page: String, videoKey: String) -> Self {
    Self("add", ["url": url, "title": title, "playOnly": true, "page": page, "videoKey": videoKey])
  }
  static func addDownload(url: String, title: String, path: String, streamID: String) -> Self {
    Self("add", ["url": url, "title": title, "path": path, "preview": true, "streamId": streamID])
  }
  static func linkOriginal(title: String, reference: String) -> Self {
    Self("linkMedia", ["title": title, "reference": reference])
  }
  static func checkOriginal(_ id: String) -> Self { Self("checkReference", ["id": id]) }

  static func saveMedia(_ id: String) -> Self { Self("saveMedia", ["id": id]) }
  static func deleteMedia(_ id: String) -> Self { Self("delete", ["id": id]) }
  static func renameMedia(_ id: String, name: String) -> Self { Self("renameMedia", ["id": id, "name": name]) }
  static func moveMedia(_ id: String, folder: String) -> Self { Self("moveMedia", ["id": id, "folder": folder]) }
  static func toggleFavorite(_ id: String) -> Self { Self("favorite", ["id": id]) }
  static func cancelDownload(_ id: String, url: String) -> Self {
    Self("task", ["id": id, "url": url, "status": "canceled"])
  }

  /// An empty identifier creates a folder.
  static func saveFolder(_ id: String, title: String) -> Self { Self("folder", ["id": id, "title": title]) }
  static func removeFolder(_ id: String) -> Self { Self("removeFolder", ["id": id]) }
}

// MARK: Playback and history
extension CoreCommand {
  static func played(_ id: String) -> Self { Self("played", ["id": id]) }
  static func position(_ id: String, at position: Int, duration: Int) -> Self {
    Self("position", ["id": id, "position": position, "duration": duration])
  }
  static func forgetPlayback(_ id: String) -> Self { Self("forgetPlayback", ["id": id]) }
  static let clearPlayback = Self("clearPlayback")
  static func keepPlayback(days: Int) -> Self { Self("historyPolicy", ["days": days]) }
}

// MARK: Browser
extension CoreCommand {
  static func visit(url: String, title: String) -> Self { Self("visit", ["url": url, "title": title]) }
  static let clearVisits = Self("clearHistory")

  static func saveBookmark(url: String, title: String, folder: String? = nil) -> Self {
    var args: Record = ["url": url, "title": title]
    if let folder { args["folder"] = folder }
    return Self("saveBookmark", args)
  }
  static func renameBookmark(_ id: String, name: String) -> Self { Self("renameBookmark", ["id": id, "name": name]) }
  static func moveBookmark(_ id: String, folder: String) -> Self { Self("moveBookmark", ["id": id, "folder": folder]) }
  static func removeBookmark(_ id: String) -> Self { Self("removeBookmark", ["id": id]) }

  static func createBookmarkFolder(title: String, parent: String) -> Self {
    Self("bookmarkFolder", ["id": "", "title": title, "parent": parent])
  }
  static func renameBookmarkFolder(_ id: String, title: String) -> Self {
    Self("bookmarkFolder", ["id": id, "title": title])
  }
  static func moveBookmarkFolder(_ id: String, parent: String) -> Self {
    Self("moveBookmarkFolder", ["id": id, "parent": parent])
  }
  static func removeBookmarkFolder(_ id: String) -> Self { Self("removeBookmarkFolder", ["id": id]) }
}

// MARK: Series
extension CoreCommand {
  static func createSeries(title: String, folder: String, first: String? = nil, episode: Int = 1) -> Self {
    var args: Record = ["title": title, "folder": folder]
    if let first {
      args["mediaIds"] = [first]
      args["episode"] = episode
    }
    return Self("series", args)
  }
  static func editSeries(_ id: String, title: String, folder: String) -> Self {
    Self("series", ["id": id, "title": title, "folder": folder])
  }
  /// An empty episode restores the automatic cover.
  static func seriesCover(_ id: String, episode: String) -> Self { Self("series", ["id": id, "coverId": episode]) }
  static func addEpisodes(_ media: [String], to id: String, from episode: Int) -> Self {
    Self("seriesAdd", ["id": id, "mediaIds": media, "episode": episode])
  }
  static func orderEpisodes(_ media: [String], in id: String) -> Self {
    Self("seriesOrder", ["id": id, "mediaIds": media])
  }
  static func detachEpisode(_ media: String) -> Self { Self("seriesDetach", ["id": media]) }
  static func dissolveSeries(_ id: String) -> Self { Self("seriesDissolve", ["id": id]) }
  static func toggleSeriesFavorite(_ id: String) -> Self { Self("seriesFavorite", ["id": id]) }
}

// MARK: Subtitles
extension CoreCommand {
  static func studio(_ id: String, target: String) -> Self { Self("studio", ["id": id, "target": target]) }
  static func export(_ id: String, format: String, mode: String, run: String, translation: String) -> Self {
    Self("export", ["id": id, "format": format, "mode": mode, "run": run, "translation": translation])
  }
  static func embeddedTracks(_ id: String, target: String) -> Self {
    Self("embeddedTracks", ["id": id, "target": target])
  }
  static func useEmbeddedTrack(_ id: String, index: Int, selection: TrackSelection) -> Self {
    Self("embeddedTracks", selection.args.merging(["id": id, "index": index]) { _, new in new })
  }
  static func useText(_ id: String, segments: [Record], language: String? = nil, selection: TrackSelection) -> Self {
    var args = selection.args
    args["id"] = id
    args["segments"] = segments
    if let language { args["language"] = language }
    return Self("reuseText", args)
  }
  static func playlistTracks(_ master: String, target: String) -> Self {
    Self("captionPlan", ["content": master, "target": target])
  }
  static func playlistParts(_ playlist: String) -> Self { Self("captionPlan", ["content": playlist]) }
  static func rankTracks(_ tracks: [Record], target: String) -> Self {
    Self("captionPlan", ["tracks": tracks, "target": target])
  }
}

// MARK: Models and saved voices
extension CoreCommand {
  static func installModel(_ id: String) -> Self { Self("install", ["id": id]) }
  static func removeModel(_ id: String) -> Self { Self("removeModel", ["id": id]) }
  static let releaseTranslation = Self("releaseTranslation")
  static func translationIdle(minutes: Int) -> Self { Self("translationIdle", ["minutes": minutes]) }
  static let voiceprintUsage = Self("voiceprintUsage")
  static let clearVoiceprints = Self("clearVoiceprints")
}

/// Discovery has no selection. A manual choice on a new video can have generation zero.
enum TrackSelection: Equatable {
  case automatic
  case manual(generation: Int?)

  init(generation: Int?) { self = generation.map { .manual(generation: $0) } ?? .automatic }

  var args: Record {
    switch self {
    case .automatic: return ["manualTrack": false]
    case let .manual(generation):
      guard let generation else { return ["manualTrack": true] }
      return ["manualTrack": true, "selectionGeneration": generation]
    }
  }
}
