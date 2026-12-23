import Foundation

extension Dictionary where Key == String, Value == Any {
  var serverID: String? {
    let url = s("url")
    guard url.hasPrefix("nas://") else { return nil }
    return url.dropFirst(6).split(separator: "/").first.map(String.init)
  }
  var remoteID: String { s("ID") + s("Source") }
  var isFolder: Bool { n("Folder") == 1 }
  var isShow: Bool { isFolder && s("Type") == "series" }
  /// What a picture as wide as the screen should use: the backdrop, and the poster only without one.
  var widePicture: String { s("Backdrop").isEmpty ? s("Poster") : s("Backdrop") }

  /// A share only knows file names. The extension reads better as a detail than as part of the title.
  var fileTitle: (name: String, kind: String)? {
    let title = s("Title") as NSString
    guard !isFolder, ["mp4", "mkv", "mov", "m4v", "webm"].contains(title.pathExtension.lowercased()),
          !title.deletingPathExtension.isEmpty else { return nil }
    return (title.deletingPathExtension, title.pathExtension.uppercased())
  }

  /// Year and length. Servers that only send a ready-made line keep it.
  var titleDetail: String {
    let parts = [n("Year") > 0 ? String(n("Year")) : nil, n("Duration") > 0 ? timeLabel(n("Duration")) : nil].compactMap { $0 }
    return parts.isEmpty ? s("Detail") : parts.joined(separator: "  ·  ")
  }

  /// A title that only exists on its server so far. The library adds it once it is played.
  var remoteTitle: Record? { identifier.hasPrefix(RemoteTitle.prefix) ? self["remote"] as? Record : nil }

  /// Outside its show an episode needs the show's name and number to be recognised.
  func namedEpisode(_ show: String) -> Record {
    guard s("Type") == "episode", n("Episode") > 0 else { return self }
    var named = self
    named["Title"] = String(format: "%@ S%02dE%02d %@", show, n("Season"), n("Episode"), s("Title"))
    return named
  }
}

struct RemoteTitle: Identifiable {
  static let prefix = "remote:"
  let server: MediaServer
  let item: Record
  var id: String { server.id + item.remoteID }

  /// Stands in for a server title wherever a library film is expected.
  static func standIn(_ server: MediaServer, _ item: Record, wide: Bool = false) -> Record {
    ["id": prefix + item.remoteID, "title": item.fileTitle?.name ?? item.s("Title"), "kind": "online_stream",
     "url": item.s("Source").isEmpty ? "nas://\(server.id)/" : item.s("Source"),
     "poster": wide ? item.widePicture : item.s("Poster"), "remote": item]
  }

  /// What one server can put on the stage. Films already started keep their progress, and posters come from the server.
  static func stage(_ shelf: RemoteShelf, media: [Record]) -> [Record] {
    let known = media.filter { $0.serverID == shelf.server.id }
    let sources = Dictionary(shelf.items.filter { !$0.s("Source").isEmpty }.map { ($0.s("Source"), $0) }) { first, _ in first }
    let urls = Set(known.map { $0.s("url") })
    let started = known.map { video -> Record in
      var video = video
      if let poster = sources[video.s("url")]?.widePicture, !poster.isEmpty { video["poster"] = poster }
      return video
    }
    return started + (shelf.items.filter { !$0.widePicture.isEmpty } + shelf.framed)
      .filter { !urls.contains($0.s("Source")) }.map { standIn(shelf.server, $0, wide: true) }
  }
}

/// How far an episode has been watched, here or on another device that uses the same server.
func watchedPart(_ item: Record, _ local: Record?) -> Double {
  if let local, local.watched > 0 { return local.watched }
  return min(1, max(0, (item["Watched"] as? NSNumber)?.doubleValue ?? 0))
}

/// Resume the episode in progress. Otherwise start after the last finished one.
func nextEpisode(_ watched: [Double]) -> Int? {
  if let current = watched.lastIndex(where: { $0 >= 0.01 && $0 < 0.95 }) { return current }
  let done = watched.lastIndex { $0 >= 0.95 } ?? -1
  return watched.isEmpty ? nil : done + 1 < watched.count ? done + 1 : 0
}

/// A long season in parts one can take in at a glance. A short rest joins the part before it.
func episodeParts(_ count: Int) -> [Range<Int>] {
  guard count > 18 else { return [0 ..< count] }
  let size = count <= 120 ? 12 : count <= 400 ? 25 : 50
  var parts = stride(from: 0, to: count, by: size).map { $0 ..< min($0 + size, count) }
  if let rest = parts.last, rest.count <= size / 4 {
    parts.removeLast(2)
    parts.append((rest.lowerBound - size) ..< rest.upperBound)
  }
  return parts
}
