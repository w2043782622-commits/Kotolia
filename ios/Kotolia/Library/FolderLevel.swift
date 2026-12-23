import Foundation

/// Lets only a few jobs run at a time, in the order they came.
actor Turnstile {
  private var free: Int
  private var queue = [CheckedContinuation<Void, Never>]()
  init(_ limit: Int) { free = limit }

  private func enter() async {
    if free > 0 { free -= 1 } else { await withCheckedContinuation { queue.append($0) } }
  }
  private func leave() { if queue.isEmpty { free += 1 } else { queue.removeFirst().resume() } }

  nonisolated func pass<T: Sendable>(_ work: @Sendable () async -> T) async -> T {
    await enter()
    let result = await work()
    await leave()
    return result
  }
}

/// What has been read from one server's folders, shared by covers and pages.
@MainActor
final class RemoteFolders: ObservableObject {
  typealias Reader = (_ id: String, _ start: Int) async throws -> Record
  let server: MediaServer
  /// First pages by folder. Covers show them and opening the folder starts from them.
  @Published fileprivate(set) var peeks = [String: Record]()
  fileprivate let read: Reader
  private let gate = Turnstile(2)
  private var asked = Set<String>()
  private(set) lazy var root = FolderLevel(self, [])

  init(_ server: MediaServer, read: Reader? = nil) {
    self.server = server
    self.read = read ?? { try await RemoteMedia.list(server, $0, start: $1) }
  }

  func level(_ trail: [Record]) -> FolderLevel { FolderLevel(self, trail) }

  func peek(_ id: String) async {
    guard peeks[id] == nil, asked.insert(id).inserted else { return }
    // The folder itself reports a problem when it is opened.
    await gate.pass { @MainActor in
      if peeks[id] == nil, let page = try? await read(id, 0) { peeks[id] = page }
    }
    asked.remove(id)
  }
}

/// One folder with its own titles. A deeper folder is another level, and this one stays as it was.
@MainActor
final class FolderLevel: ObservableObject, Hashable {
  nonisolated static func == (left: FolderLevel, right: FolderLevel) -> Bool { left === right }
  nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

  private let folders: RemoteFolders
  let trail: [Record]
  let id: String
  @Published private(set) var rows = [Record]()
  @Published private(set) var total = 0
  @Published private(set) var more = false
  @Published private(set) var loading = true
  @Published private(set) var error = ""
  @Published var query = ""
  private var next = 0
  private var fresh = false
  private var turn = 0

  /// What the cover already showed is there from the first frame, so the page arrives complete.
  init(_ folders: RemoteFolders, _ trail: [Record]) {
    self.folders = folders
    self.trail = trail
    id = trail.last?.s("ID") ?? ""
    if let page = folders.peeks[id] {
      take(page, first: true)
      loading = false
    }
  }

  var server: MediaServer { folders.server }
  var title: String { trail.last?.s("Title") ?? server.name }
  var visible: [Record] { query.isEmpty ? rows : rows.filter { $0.s("Title").localizedCaseInsensitiveContains(query) } }

  private func take(_ page: Record, first: Bool) {
    let items = page.list("items")
    let all = first ? items : rows + items
    if !(rows as NSArray).isEqual(to: all) { rows = all }
    next = page.n("next")
    more = page.n("more") == 1
    total = page.n("total")
  }

  /// Make sure that what the cover knew is still true.
  func open() async { if !fresh { await reload() } }

  /// Titles stay in place until the new ones have arrived.
  func reload() async {
    await load(0) { page in
      // Pages read further down stay when the first one has not changed.
      if rows.count <= page.list("items").count
          || !(Array(rows.prefix(page.list("items").count)) as NSArray).isEqual(to: page.list("items")) { take(page, first: true) }
      folders.peeks[id] = page
      fresh = true
    }
  }

  func loadMore() async {
    guard more, !loading else { return }
    await load(next) { take($0, first: false) }
  }

  /// Only the latest request may change the page.
  private func load(_ start: Int, _ use: (Record) -> Void) async {
    turn += 1
    let mine = turn
    loading = true
    error = ""
    do {
      let page = try await folders.read(id, start)
      guard mine == turn else { return }
      use(page)
    } catch {
      guard mine == turn else { return }
      self.error = error is CancellationError ? "" : ((error as? ServerFailure) ?? ServerFailure()).label
    }
    loading = false
  }
}
