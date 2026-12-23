import Foundation

/// One library of a media server. Its titles are read when its row first comes into view.
@MainActor
final class RemoteLibrary: ObservableObject, Identifiable {
  let server: MediaServer
  let folder: Record
  @Published private(set) var titles: [Record]?
  @Published private(set) var error = ""
  /// The title that stands for the whole library.
  @Published private(set) var face: Record?
  @Published private(set) var total = 0
  /// Titles read so far that the wall has not shown yet.
  var waiting = [Record]()
  private var next = 0
  private var more = true
  private var reading: Task<Void, Error>?

  init(_ server: MediaServer, _ folder: Record) {
    self.server = server
    self.folder = folder
  }

  nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
  var ended: Bool { !more && waiting.isEmpty }

  /// Enough for a tile in the index: a few titles instead of a whole page.
  func peek() async {
    guard face == nil, titles == nil, let page = try? await RemoteMedia.list(server, folder.s("ID"), limit: 6) else { return }
    show(page)
  }

  private func show(_ page: Record) {
    let rows = page.list("items")
    face = rows.first { !$0.s("Backdrop").isEmpty } ?? rows.first { !$0.s("Poster").isEmpty }
    total = page.n("total")
  }

  func open() async { if titles == nil { try? await read() } }
  func refill(_ count: Int) async throws { if more && waiting.count < count { try await read() } }

  private func read() async throws {
    // Rows and the wall can ask at the same moment. They share one request.
    if let reading { return try await reading.value }
    let work = Task {
      defer { reading = nil }
      error = ""
      do {
        let page = try await RemoteMedia.list(server, folder.s("ID"), start: next)
        let rows = page.list("items").filter { !$0.s("Poster").isEmpty || !$0.s("Source").isEmpty || $0.isFolder }
        if titles == nil { show(page) }
        next = page.n("next")
        more = page.n("more") == 1
        waiting += rows
        if titles == nil { titles = rows }
      } catch {
        self.error = ((error as? ServerFailure) ?? ServerFailure()).label
        throw error
      }
    }
    reading = work
    try await work.value
  }
}

/// Titles taken in turn from each queue, so films and shows are mixed instead of following one another.
func takeInTurn<T>(_ queues: [[T]], _ count: Int) -> (taken: [T], rest: [[T]]) {
  var rest = queues.map { ArraySlice($0) }
  var taken = [T]()
  while taken.count < count {
    let before = taken.count
    for index in rest.indices where taken.count < count { if let first = rest[index].popFirst() { taken.append(first) } }
    if taken.count == before { break }
  }
  return (taken, rest.map(Array.init))
}

/// Every title on a media server in one endless wall. Pages are read shortly before they scroll into view.
@MainActor
final class RemoteWall: ObservableObject {
  private static let step = 30
  private let libraries: [RemoteLibrary]
  private var seen = Set<String>()
  private var busy = false
  @Published private(set) var rows = [Record]()
  @Published private(set) var ended = false
  @Published private(set) var error = ""

  init(_ libraries: [RemoteLibrary]) { self.libraries = libraries }

  /// A small collection is already in full view in its rows, so the wall would only repeat it.
  func worthwhile(_ perRow: Int) -> Bool {
    libraries.contains { library in library.titles.map { $0.count > perRow } ?? library.error.isEmpty }
  }

  func more() async {
    guard !busy, !ended else { return }
    busy = true
    error = ""
    defer { busy = false }
    do {
      let count = rows.count
      // A page can hold only titles already on the wall, so go on until something new appears.
      while rows.count == count && !ended {
        // A few libraries at a time. The next one joins when one of them runs out.
        let current = Array(libraries.filter { !$0.ended }.prefix(4))
        for library in current { try await library.refill(Self.step) }
        let (taken, rest) = takeInTurn(current.map(\.waiting), Self.step)
        for (library, left) in zip(current, rest) { library.waiting = left }
        let new = taken.filter { seen.insert($0.remoteID).inserted }
        if !new.isEmpty { rows += new }
        ended = libraries.allSatisfy(\.ended)
      }
    } catch { self.error = ((error as? ServerFailure) ?? ServerFailure()).label }
  }
}
