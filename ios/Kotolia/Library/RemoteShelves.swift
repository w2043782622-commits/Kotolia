import Foundation

enum LibraryScope {
  static let device = "device"
  static let server = "server:"
}

extension MediaServer {
  var scope: String { LibraryScope.server + id }
  var isCatalog: Bool { ["jellyfin", "emby", "plex"].contains(kind) }
}

private func label(_ error: Error) -> String { ((error as? ServerFailure) ?? ServerFailure()).label }

/// Titles from one server, ready to stand beside local films.
struct RemoteShelf: Identifiable {
  let server: MediaServer
  var items = [Record]()
  /// The libraries of a media server, in the server's own order.
  var libraries = [RemoteLibrary]()
  var wall: RemoteWall?
  /// Films on a share whose frames are ready, so the stage never opens on a blank picture.
  var framed = [Record]()
  /// Every frame was tried. Connecting another server interrupts the work, which then goes on where it stopped.
  var developed = false
  var loading = true
  var error = ""
  var id: String { server.id }
}

@MainActor
final class RemoteShelves: ObservableObject {
  @Published private(set) var shelves = [RemoteShelf]()
  /// False until the saved accounts have been read once.
  private(set) var listed = false
  private var folders = [MediaServer: RemoteFolders]()
  private var shows = [String: RemoteShow]()
  /// Covers look their server up by the address in the library.
  private(set) static var known = [String: MediaServer]()
  static func server(of item: Record) -> MediaServer? { item.serverID.flatMap { known[$0] } }
  private var work: Task<Void, Never>?

  func named(_ id: String?) -> MediaServer? { shelves.first { $0.id == id }?.server }
  func shelf(scope: String) -> RemoteShelf? { shelves.first { $0.server.scope == scope } }

  /// Browsing keeps its place while a film plays or another tab is open.
  func folders(_ server: MediaServer) -> RemoteFolders {
    if let saved = folders[server] { return saved }
    let new = RemoteFolders(server)
    folders[server] = new
    return new
  }

  func show(_ server: MediaServer, _ row: Record) -> RemoteShow {
    let key = server.id + row.s("ID")
    if let saved = shows[key], saved.server == server { return saved }
    let new = RemoteShow(server, row)
    shows[key] = new
    return new
  }

  /// Keep shelves that already have titles. A changed account or an explicit retry reads the server again.
  func refresh(retry: String? = nil) {
    let previous = work
    work = Task {
      previous?.cancel()
      await previous?.value
      guard let servers = try? await MediaAccounts.shared.all() else { return }
      listed = true
      Self.known = Dictionary(servers.map { ($0.id, $0) }) { _, new in new }
      shelves = servers.map { server in shelves.first { $0.server == server } ?? RemoteShelf(server: server) }
      await withTaskGroup(of: Void.self) { group in
        for shelf in shelves {
          if shelf.items.isEmpty || shelf.id == retry { group.addTask { await self.load(shelf.server) } }
          else if !shelf.server.isCatalog && !shelf.developed { group.addTask { await self.frame(shelf.server) } }
        }
      }
    }
  }

  private func change(_ server: MediaServer, _ edit: (inout RemoteShelf) -> Void) {
    guard let index = shelves.firstIndex(where: { $0.server == server }) else { return }
    edit(&shelves[index])
  }

  private func load(_ server: MediaServer) async {
    change(server) { $0.loading = true; $0.error = "" }
    do {
      let root = try await RemoteMedia.list(server).list("items")
      try Task.checkCancellation()
      guard server.isCatalog else {
        // Folders come first and show their own contents.
        change(server) { $0.items = Array(root.prefix(18)); $0.loading = false }
        return await frame(server)
      }
      let libraries = root.filter(\.isFolder).map { RemoteLibrary(server, $0) }
      // Enough for the stage and the first screen. The other libraries are read when they scroll into view.
      let first = libraries.prefix(3)
      await withTaskGroup(of: Void.self) { group in for library in first { group.addTask { await library.open() } } }
      try Task.checkCancellation()
      var seen = Set<String>()
      let items = first.flatMap { ($0.titles ?? []).prefix(18) }.filter { seen.insert($0.remoteID).inserted }.prefix(18)
      change(server) {
        $0.items = Array(items)
        $0.libraries = libraries
        $0.wall = RemoteWall(libraries)
        $0.loading = false
        if !first.isEmpty, first.allSatisfy({ $0.titles == nil }) { $0.error = first.first?.error ?? "" }
      }
    } catch {
      change(server) { $0.loading = false; $0.error = error is CancellationError ? "" : label(error) }
    }
  }

  /// Find the first films on a share and read a frame of each.
  private func frame(_ server: MediaServer) async {
    guard let items = shelves.first(where: { $0.server == server })?.items else { return }
    let folders = folders(server)
    var films = items.filter { !$0.s("Source").isEmpty }
    for child in items.filter(\.isFolder).prefix(4) where films.count < 5 {
      await folders.peek(child.s("ID"))
      films += (folders.peeks[child.s("ID")]?.list("items") ?? []).filter { !$0.s("Source").isEmpty }.prefix(2)
    }
    var ready = [Record]()
    for film in films.prefix(5) {
      if Task.isCancelled { return }
      if await RemoteStills.frame(server, film.s("Source"), large: false) != nil { ready.append(film) }
      // The first frame opens the stage and the others join it, unless a fuller set is already there.
      change(server) { if ready.count > $0.framed.count { $0.framed = ready } }
    }
    if Task.isCancelled { return }
    change(server) { $0.framed = ready; $0.developed = true }
  }

  /// Gets a source ready before it is shown. A slow server only holds the page back for a moment.
  func prepare(_ scope: String, media: [Record], revision: Int) async {
    guard let shelf = shelf(scope: scope) else { return }
    let server = shelf.server
    var pending = true
    let work = Task {
      await withTaskGroup(of: Void.self) { group in
        let root = folders(server).root
        group.addTask {
          await root.open()
          guard shelf.libraries.isEmpty else { return }
          for item in await root.rows.prefix(6) { _ = await PosterCache.image(server, item.s("Poster")) }
        }
        for item in LibraryContents(RemoteTitle.stage(shelf, media: media), folder: "all", search: "").featured.prefix(2) {
          group.addTask { _ = await VideoCover.tone(item, revision: revision) }
        }
        for library in shelf.libraries.prefix(3) { group.addTask { await library.peek() } }
        if let library = shelf.libraries.first {
          group.addTask {
            await library.open()
            for item in (await library.titles ?? []).prefix(4) { _ = await PosterCache.image(server, item.s("Poster")) }
          }
        }
      }
      pending = false
    }
    for _ in 0 ..< 30 where pending && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
    if Task.isCancelled { work.cancel() }
  }
}
