import Foundation

extension Dictionary where Key == String, Value == Any {
  var collectionID: String { s("seriesId").isEmpty ? identifier : s("seriesId") }
  fileprivate func matchesTitle(_ term: String) -> Bool {
    func matches(_ text: String) -> Bool {
      text.filter { !$0.isWhitespace }.localizedCaseInsensitiveContains(term)
    }
    if matches(s("title")) || matches(displayTitle) { return true }
    guard isEpisode else { return false }
    let number = n("episode")
    return ["第\(number)集", "第\(number)話", "第\(number)话", "EP\(number)", "Episode\(number)"]
      .contains { matches(displayTitle + $0) }
  }
  var onDevice: Bool { s("kind") != "online_stream" }
  var watched: Double {
    let length = n("duration")
    return length > 0 ? Swift.min(1, Swift.max(0, Double(n("position")) / Double(length))) : 0
  }
  var isEpisode: Bool { collectionID != identifier }
  var displayTitle: String {
    let name = s("seriesTitle").isEmpty ? s("title") : s("seriesTitle")
    return isEpisode ? name : name.withoutVideoExtension
  }
}

extension String {
  /// A file keeps its name in the library. On screen the container it came in is noise.
  var withoutVideoExtension: String {
    let name = self as NSString
    guard ["mp4", "mkv", "mov", "m4v", "webm"].contains(name.pathExtension.lowercased()), !name.deletingPathExtension.isEmpty else { return self }
    return name.deletingPathExtension
  }
}

enum LibrarySort: String, CaseIterable {
  case added = "Recently added"
  case played = "Recently played"
  case title = "By title"
}

struct LibraryContents {
  private(set) var inProgress: [Record] = []
  private(set) var videos: [Record] = []
  private(set) var emptySeries: [Record] = []
  private(set) var counts: [String: Int] = [:]
  private(set) var episodes: [String: [Record]] = [:]

  init(_ media: [Record], folder: String, search: String, series: [Record] = []) {
    let query = search.filter { !$0.isWhitespace }
    var seen = [String: Set<String>]()
    var order = [String]()
    var resumed = Set<String>()
    for item in media {
      let id = item.collectionID
      let favorite = item.n("favorite") == 1
      let group = item.s("folder")
      seen["all", default: []].insert(id)
      seen[group, default: []].insert(id)
      if favorite { seen["favorites", default: []].insert(id) }
      guard folder == "all" || (folder == "favorites" && favorite) || folder == group
              || (folder == LibraryScope.device && item.onDevice),
            query.isEmpty || item.matchesTitle(query) else { continue }
      if episodes[id] == nil { order.append(id) }
      episodes[id, default: []].append(item)
      let time = item.n("position")
      let duration = item.n("duration")
      if query.isEmpty && time > 0 && (duration <= 0 || time < duration),
         resumed.insert(id).inserted {
        inProgress.append(item)
      }
    }
    // Empty series are first-class library entries, never synthetic playable videos.
    let populated = seen["all", default: []]
    for show in series where !populated.contains(show.identifier) {
      let group = show.s("folder")
      let favorite = show.n("favorite") == 1
      seen["all", default: []].insert(show.identifier)
      seen[group, default: []].insert(show.identifier)
      if favorite { seen["favorites", default: []].insert(show.identifier) }
      if (folder == "all" || folder == group || (folder == "favorites" && favorite))
          && (query.isEmpty || show.matchesTitle(query)) {
        emptySeries.append(show)
      }
    }
    counts = seen.mapValues(\.count)
    for id in order {
      episodes[id]?.sort { $0.n("episode") < $1.n("episode") }
      if let first = episodes[id]?.first { videos.append(first) }
    }
  }

  // Show unfinished titles first. The catalog keeps the complete resume list.
  var featured: [Record] {
    let recent = inProgress.sorted { $0.n("playedOrder") > $1.n("playedOrder") }.prefix(5)
    let ids = Set(recent.map(\.collectionID))
    return Array(recent) + videos.lazy.filter { !ids.contains($0.collectionID) }.prefix(5 - recent.count)
  }

  // Rank a series by its newest episode or most recent play, independently of the cover.
  func orderedVideos(_ order: LibrarySort) -> [Record] {
    if order == .title {
      return videos.sorted { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
    }
    let field = order == .played ? "playedOrder" : "addedOrder"
    let ranks = episodes.mapValues { rows in rows.map { $0.n(field) }.max() ?? 0 }
    return videos.sorted { ranks[$0.collectionID, default: 0] > ranks[$1.collectionID, default: 0] }
  }

  func cover(for video: Record) -> Record {
    let cover = video.s("coverId")
    guard !cover.isEmpty, let chosen = episodes[video.collectionID]?.first(where: { $0.identifier == cover })
    else { return episodes[video.collectionID]?.first ?? video }
    return chosen
  }

  var isEmpty: Bool { videos.isEmpty && emptySeries.isEmpty }
}

extension Array where Element == String {
  func recordingQuery(_ raw: String) -> [String] {
    let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty, term.utf16.count <= 160 else { return self }
    return Array(([term] + filter { $0.caseInsensitiveCompare(term) != .orderedSame }).prefix(10))
  }
}


enum EpisodeQueue {
  static func ordered(_ media: [Record], for item: Record) -> [Record] {
    guard item.isEpisode else { return [] }
    return media.filter { $0.collectionID == item.collectionID }
      .sorted { $0.n("episode") < $1.n("episode") }
  }

  static func next(after item: Record, in media: [Record]) -> Record? {
    let items = ordered(media, for: item)
    guard let index = items.firstIndex(where: { $0.identifier == item.identifier }),
          index + 1 < items.count else { return nil }
    return items[index + 1]
  }
}
