import Foundation

/// One season with its episodes. A show without seasons is a single one.
struct RemoteSeason: Identifiable {
  let row: Record
  var episodes: [Record]?
  var error = ""
  /// The part of a long season picked by hand. Until then the page follows what is being watched.
  var part: Range<Int>?
  var id: String { row.s("ID") }
}

/// A show on a media server. Only the season on screen is read.
@MainActor
final class RemoteShow: ObservableObject, Hashable {
  nonisolated static func == (left: RemoteShow, right: RemoteShow) -> Bool { left === right }
  nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

  let server: MediaServer
  let row: Record
  @Published private(set) var seasons: [RemoteSeason]?
  @Published var chosen = 0
  @Published private(set) var error = ""
  private var lastSeason: Preference<String?> { .lastSeason(server: server.id, show: row.s("ID")) }

  init(_ server: MediaServer, _ row: Record) {
    self.server = server
    self.row = row
  }

  var season: RemoteSeason? { seasons.flatMap { $0.indices.contains(chosen) ? $0[chosen] : nil } }

  func show(_ part: Range<Int>) { if season != nil { seasons?[chosen].part = part } }
  /// Come back to the season last watched here.
  func remember() { UserDefaults.standard[lastSeason] = season?.id }

  private func all(_ id: String) async throws -> [Record] {
    var rows = [Record]()
    var next = 0
    while rows.count < 2000 {
      let page = try await RemoteMedia.list(server, id, start: next)
      rows += page.list("items")
      guard page.n("more") == 1 else { break }
      next = page.n("next")
    }
    return rows
  }

  private static func label(_ error: Error) -> String { ((error as? ServerFailure) ?? ServerFailure()).label }

  func load() async {
    if seasons == nil {
      error = ""
      do {
        let rows = try await all(row.s("ID"))
        // Specials are season zero and belong after the story.
        func order(_ row: Record) -> Int { row.n("Season") == 0 ? .max : row.n("Season") }
        var listed = rows.filter(\.isFolder).enumerated()
          .sorted { (order($0.element), $0.offset) < (order($1.element), $1.offset) }.map { RemoteSeason(row: $0.element) }
        let loose = rows.filter { !$0.isFolder }
        if !loose.isEmpty { listed.append(RemoteSeason(row: row, episodes: loose)) }
        guard seasons == nil else { return }
        let last = UserDefaults.standard[lastSeason]
        chosen = listed.firstIndex { $0.id == last } ?? 0
        seasons = listed
      } catch {
        self.error = Self.label(error)
        return
      }
    }
    let index = chosen
    guard let current = season, current.episodes == nil else { return }
    seasons?[index].error = ""
    do {
      let episodes = try await all(current.id).filter { !$0.isFolder }
      seasons?[index].episodes = episodes
    } catch { seasons?[index].error = Self.label(error) }
  }
}
