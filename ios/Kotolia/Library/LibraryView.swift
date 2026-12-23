import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
  @Binding var folder: String
  @EnvironmentObject private var pages: LibraryPages
  /// The chip answers at once. The page follows as soon as the source has something to show.
  @State private var going: String?
  @State private var turn: Task<Void, Never>?
  @State private var creatingSeries = false
  @State private var adding: Record?
  @State private var searching = false
  @State private var pinned = false
  @State private var facing = false
  @State private var inspecting: RemoteTitle?
  @Environment(\.horizontalSizeClass) private var widthClass
  @Environment(\.colorScheme) private var scheme
  @Environment(\.barsBeside) private var barsBeside
  let openBrowser: () -> Void
  @EnvironmentObject private var store: LibraryStore
  @EnvironmentObject private var remote: RemoteShelves
  @State private var picking = false
  @State private var network = false
  @State private var removing: Record?
  @State private var editingFolder = false
  @State private var folderID = ""
  @State private var name = ""
  @State private var filingID: String?
  @State private var deletingFolder = false
  @State private var moving: Record?

  private var folders: [Record] { store.state.list("folders") }
  private var series: [Record] { store.state.list("series") }
  private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    NavigationStack(path: $pages.stack) {
      libraryPage
        .navigationDestination(for: LibraryPage.self) { page in
          switch page {
          case .series(let id): SeriesDetail(seriesID: id)
          case .show(let show): ShowPage(show: show)
          case .categories(let server): CategoryGallery(server: server) { visit($0, $1) }
          case .folder(let level):
            FolderPage(level: level, up: { pages.up(to: $0) }) { visit(level.server, $0, level.trail) }
          }
        }
        .onChange(of: series.map(\.identifier)) { pages.keepSeries(Set($0)) }
    }
    .onAppear { remote.refresh() }
    .onReceive(remote.$shelves) { shelves in
      // A removed server cannot stay selected. Wait for the first listing before deciding.
      if folder.hasPrefix(LibraryScope.server), remote.listed, !shelves.contains(where: { $0.server.scope == folder }) {
        folder = "all"
        pages.stack = []
      }
    }
    .sheet(item: $inspecting) { MovieInformation(title: $0) }
    .newSeriesDialog(isPresented: $creatingSeries, folder: folder) { id in
      if !folders.contains(where: { $0.identifier == folder }) { folder = "all" }
      pages.open(.series(id))
    }
    .seriesPicker(video: $adding)
    .alert(folderID.isEmpty ? AppLanguage.text("New folder") : AppLanguage.text("Rename"), isPresented: $editingFolder) {
      TextField("Folder name", text: $name)
      Button("Save") {
        store.saveFolder(id: folderID, title: trimmedName, filing: filingID)
      }.disabled(trimmedName.isEmpty || trimmedName.count > 40)
      Button("Cancel", role: .cancel) {}
    }
    .alert("Delete folder?", isPresented: $deletingFolder) {
      Button("Delete", role: .destructive) {
        store.change("removeFolder", ["id": folder])
        folder = "all"
      }
      Button("Cancel", role: .cancel) {}
    } message: { Text("Videos move to Unfiled. Subtitles and playback positions are kept.") }
    .confirmationDialog("Move to folder", isPresented: Binding(
      get: { moving != nil }, set: { if !$0 { moving = nil } }), presenting: moving
    ) { item in
      Button("New folder") { editFolder(filing: item.identifier) }
      if !item.s("folder").isEmpty {
        Button("Unfiled") { store.change("moveMedia", ["id":item.identifier, "folder":""]) }
      }
      ForEach(folders, id: \.identifier) { target in
        Button(target.s("title")) { store.change("moveMedia", ["id":item.identifier, "folder":target.identifier]) }
          .disabled(item.s("folder") == target.identifier)
      }
    }
    .modifier(LibrarySearchPresentation(isPresented: $searching, wide: widthClass == .regular) { visit($0, $1) })
    .sheet(isPresented: $network) { AddServer { folder = $0 } }
    .fileImporter(isPresented: $picking, allowedContentTypes: [.movie, .video]) { result in
      do { store.importVideo(try result.get()) } catch { store.note = AppLanguage.text("Unable to open the selected file") }
    }
    .alert("Copy video to library?", isPresented: Binding(
      get: { store.copyOffer != nil && store.busy.isEmpty }, set: { if !$0 { store.copyOffer = nil } }),
      presenting: store.copyOffer
    ) { picked in
      Button("Copy") { store.copyVideo(picked) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("This video can’t be reopened or read at arbitrary positions. A copy will use extra storage.")
    }
    .alert(
      AppLanguage.text("Remove video and subtitles?"),
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      presenting: removing
    ) { item in
      Button("Remove", role: .destructive) { store.change("delete", ["id": item.identifier]) }
      Button("Cancel", role: .cancel) {}
    } message: { item in
      if !item.s("reference").isEmpty {
        Text("The link and subtitles will be removed. The original file stays where it is.")
      } else if item.s("kind") == "online_stream" {
        Text("The link and its subtitles will be removed from this library.")
      } else {
        Text(String(format: AppLanguage.text("The copy of %@ in Kotolia will be deleted."), item.s("title")))
      }
    }
  }

  private var choices: [ScopeChoice] {
    var rows = [ScopeChoice(id: "all", title: AppLanguage.text("All videos"))]
    if !remote.shelves.isEmpty { rows.append(ScopeChoice(id: LibraryScope.device, title: AppLanguage.text("source_device"), icon: "iphone")) }
    rows += remote.shelves.map { ScopeChoice(id: $0.server.scope, title: $0.server.name, icon: $0.server.symbol) }
    rows.append(ScopeChoice(id: "favorites", title: AppLanguage.text("Favorites"), icon: "star.fill"))
    rows += folders.map { ScopeChoice(id: $0.identifier, title: $0.s("title"), icon: "folder.fill") }
    if !folders.isEmpty { rows.append(ScopeChoice(id: "", title: AppLanguage.text("Unfiled"), icon: "tray.fill")) }
    return rows
  }

  private var actions: LibraryActions {
    LibraryActions(choose: choose, connect: { network = true }, episodes: { pages.open(.series($0)) },
                   add: { adding = $0 }, move: { moving = $0 }, remove: { removing = $0 }, inspect: { visit($0, $1) },
                   index: { pages.open(.categories($0)) }) { id, item, play in
      guard let server = remote.named(id) else { return }
      if item.isFolder { visit(server, item) }
      else if play { store.openRemote(item, poster: PosterCache.saved(server, item.s("Poster"))) }
      else { inspecting = RemoteTitle(server: server, item: item) }
    }
  }

  private func choose(_ next: String) {
    turn?.cancel()
    guard next != folder else { going = nil; return }
    going = next
    turn = Task {
      await remote.prepare(next, media: store.media, revision: store.coverRevision)
      guard !Task.isCancelled else { return }
      Dissolve.over {
        folder = next
        going = nil
      }
    }
  }

  private func visit(_ server: MediaServer, _ item: Record, _ trail: [Record] = []) {
    if item.isShow { pages.open(.show(remote.show(server, item))) }
    else if item.isFolder { pages.open(.folder(remote.folders(server).level(trail + [item]))) }
    // Plain files have nothing more to say about themselves, so they start right away.
    else if server.isCatalog { inspecting = RemoteTitle(server: server, item: item) }
    else { store.openRemote(item) }
  }

  private var libraryPage: some View {
    let all = LibraryContents(store.media, folder: "all", search: "", series: series)
    let grid = folder == "all" ? all : LibraryContents(store.media, folder: folder, search: "", series: series)
    // Every source has its own film in front.
    let staged = remote.shelf(scope: folder).map {
      LibraryContents(RemoteTitle.stage($0, media: store.media), folder: "all", search: "")
    } ?? grid
    let onStage = !staged.featured.isEmpty && !pinned && !facing
    return home(all, grid, staged)
    .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    .toolbarBackground(.hidden, for: .navigationBar)
    .toolbar {
      if #available(iOS 26, *) {
        ToolbarItem(placement: .navigationBarLeading) { title(onStage || facing) }.sharedBackgroundVisibility(.hidden)
      } else {
        ToolbarItem(placement: .navigationBarLeading) { title(onStage || facing) }
      }
      ToolbarItemGroup(placement: .navigationBarTrailing) {
        if !store.media.isEmpty || !remote.shelves.isEmpty {
          Button { searching = true } label: { Label("Search videos", systemImage: "magnifyingglass") }
            .tint(ink(onStage)).id(onStage).accessibilityIdentifier("library.search")
        }
        Menu {
          Button { picking = true } label: { Label("Import video", systemImage: "film") }
            .accessibilityIdentifier("library.import")
          Button { network = true } label: { Label("Connect a server", systemImage: "server.rack") }
            .accessibilityIdentifier("library.servers")
          Button { creatingSeries = true } label: { Label("New series", systemImage: "rectangle.stack.badge.plus") }
            .accessibilityIdentifier("library.newSeries")
          Button { editFolder() } label: { Label("New folder", systemImage: "folder.badge.plus") }
        } label: {
          Label("Add to library", systemImage: "plus")
        }.tint(ink(onStage)).id(onStage).accessibilityIdentifier("library.add")
      }
    }
    // White status and bar icons sit on the picture until the shelf covers it.
    .tint(onStage ? .white : Palette.accent)
    // The bar keeps its last scheme when it is given none.
    // Beside the page both bars share one scheme, though one lies on the picture and the other on the page.
    // Left alone, the glass follows what is behind each of them.
    .toolbarColorScheme(barsBeside ? nil : onStage ? .dark : scheme, for: .navigationBar)
  }

  /// The bar does not always follow a change of scheme while it scrolls, so what lies behind it decides here:
  /// a dark picture, or the page with its own light or dark ground.
  private func ink(_ onStage: Bool) -> Color {
    barsBeside ? .primary : onStage || scheme == .dark ? .white : Palette.night
  }

  @ViewBuilder private func title(_ onStage: Bool) -> some View {
    if onStage {
      HStack(spacing: 5) {
        KotoliaLogo(height: 38)
        Text(verbatim: "Kotolia").font(.title3.bold()).foregroundStyle(.white).shadow(color: .black.opacity(0.25), radius: 6)
      }.dynamicTypeSize(...DynamicTypeSize.xLarge).fixedSize().accessibilityElement(children: .ignore)
        .accessibilityLabel("Library").accessibilityIdentifier("library.heading")
    } else {
      Text("Library").font(.title.bold()).foregroundStyle(Palette.ink).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .lineLimit(1).fixedSize().accessibilityAddTraits(.isHeader).accessibilityIdentifier("library.heading")
    }
  }

  private func home(_ all: LibraryContents, _ grid: LibraryContents, _ staged: LibraryContents) -> some View {
    LibraryHome(contents: all, grid: grid, staged: staged, folder: folder, chosen: going ?? folder, choices: choices, actions: actions, pinned: $pinned, facing: $facing) {
      if let current = folders.first(where: { $0.identifier == folder }) {
        FolderOptions(rename: { editFolder(current) }, remove: { deletingFolder = true })
      }
    } welcome: {
      if remote.shelves.isEmpty && all.isEmpty {
        LibraryWelcome(open: { picking = true }, connect: { network = true }, browse: openBrowser)
      }
    }.tint(Palette.accent)
  }

  private func editFolder(_ item: Record? = nil, filing: String? = nil) {
    folderID = item?.identifier ?? ""
    name = item?.s("title") ?? ""
    filingID = filing
    editingFolder = true
  }
}
