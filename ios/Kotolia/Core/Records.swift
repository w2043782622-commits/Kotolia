import Foundation

typealias Record = [String: Any]
extension Dictionary where Key == String, Value == Any {
  func s(_ key: String) -> String { self[key] as? String ?? "" }
  func n(_ key: String) -> Int { (self[key] as? NSNumber)?.intValue ?? 0 }
  func list(_ key: String) -> [Record] { self[key] as? [Record] ?? [] }
  var identifier: String { s("id") }
}

/// The state response is replaced as one unit after a reload.
struct LibrarySnapshot {
  private let data: Record
  let bookmarks: [BookmarkRecord]
  let history: [BookmarkRecord]
  let series: [SeriesRecord]
  let downloads: [DownloadRecord]
  let models: [ModelRecord]

  init(_ data: Record = [:]) {
    self.data = data
    bookmarks = data.list("bookmarks").map(BookmarkRecord.init)
    history = data.list("history").map(BookmarkRecord.init)
    series = data.list("series").map(SeriesRecord.init)
    models = data.list("models").map(ModelRecord.init)
    downloads = data.list("tasks").map(DownloadRecord.init)
  }

  var media: [Record] { data.list("media") }
  var streams: [Record] { data.list("streams") }
  var modelPacks: [Record] { data.list("modelPacks") }
  var folders: [Record] { data.list("folders") }
  var bookmarkFolders: [Record] { data.list("bookmarkFolders") }
  var historyDays: Int { data.n("historyDays") }
  var faithfulPrompt: String { data.s("faithfulPrompt") }
  var defaults: Record? { data["defaults"] as? Record }
}

struct BookmarkRecord {
  let row: Record
  var id: String { row.identifier }
  var url: String { row.s("url") }
  var title: String { row.s("title") }
}

struct SeriesRecord {
  let row: Record
  var id: String { row.identifier }
  var folder: String { row.s("folder") }
  var favorite: Bool { row.n("favorite") == 1 }
}

struct DownloadRecord {
  let row: Record
  var id: String { row.identifier }
  var title: String { row.s("title") }
  var url: String { row.s("url") }
  var createdAt: Int { row.n("created_at") }
  var bytes: Int { row.n("downloaded_bytes") }
  var total: Int { row.n("total_bytes") }
  var segments: Int { row.n("completed_segments") }
  var count: Int { row.n("total_segments") }
  var failed: Bool { row.s("status") == "failed" }
}

struct ModelRecord {
  private let row: Record

  init(_ row: Record) { self.row = row }

  var identifier: String { row.identifier }
  var category: String { row.s("category") }
  var name: String { row.s("name") }
  var ready: Bool { row.n("ready") == 1 }
  var unavailable: Bool { row.n("unavailable") != 0 }
  var transferBytes: Int { row.n("size") }
  var artifacts: [ModelArtifact] { row.list("artifacts").map(ModelArtifact.init) }
  var installationSize: Int { artifacts.reduce(0) { $0 + $1.installBytes } }
  var notices: [Record] { row.list("notices") }
}

struct ModelArtifact {
  let row: Record
  var id: String { row.s("artifactId") }
  var transferBytes: Int { row.n("transferSizeBytes") }
  var installBytes: Int { row.n("installedSizeBytes") }
  var mirrors: [String] { row.list("mirrors").map { $0.s("url") } }
}
