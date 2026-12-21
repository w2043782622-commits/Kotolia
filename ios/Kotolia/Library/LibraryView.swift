import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
  @Binding var folder: String
  @State private var selected: String?
  @State private var creatingSeries = false
  @State private var adding: Record?
  @State private var searching = false
  @State private var browsing = false
  @Environment(\.horizontalSizeClass) private var widthClass
  @Environment(\.dynamicTypeSize) private var typeSize
  let openBrowser: () -> Void
  @EnvironmentObject private var store: LibraryStore
  @State private var picking = false
  @State private var removing: Record?
  @State private var editingFolder = false
  @State private var folderID = ""
  @State private var name = ""
  @State private var filingID: String?
  @State private var deletingFolder = false
  @State private var moving: Record?

  private var folders: [Record] { store.state.list("folders") }
  private var series: [Record] { store.state.list("series") }
  private var hasFilters: Bool { !store.media.isEmpty || !series.isEmpty || !folders.isEmpty }
  private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    let contents = LibraryContents(store.media, folder: folder, search: "", series: series)
    let home = !store.media.isEmpty
    NavigationStack {
      libraryPage(contents, home: home)
        .navigationDestination(isPresented: $browsing) {
          libraryPage(contents, home: false)
            .navigationBarBackButtonHidden()
        }
        .onChange(of: home) { if !$0 { browsing = false } }
        .navigationDestination(isPresented: Binding(
          get: { selected != nil }, set: { if !$0 { selected = nil } }
        )) {
          if let selected { SeriesDetail(seriesID: selected) }
        }
        .onChange(of: series.map(\.identifier)) { available in
          if let selected, !available.contains(selected) { self.selected = nil }
        }
    }
    .newSeriesDialog(isPresented: $creatingSeries, folder: folder) { id in
      if folder == "favorites" { folder = "all" }
      selected = id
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
    .modifier(LibrarySearchPresentation(isPresented: $searching, wide: widthClass == .regular))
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

  private var brand: some View {
    HStack(spacing: 4) {
      KotoliaLogo(height: 36)
      Text(verbatim: "Kotolia").font(.title3.bold()).dynamicTypeSize(...DynamicTypeSize.xLarge)
    }.fixedSize().accessibilityLabel("Library")
  }

  private func libraryPage(_ contents: LibraryContents, home: Bool) -> some View {
    AdaptivePanes {
      videoList(contents, filters: hasFilters, home: home)
    } primary: {
      folderList(contents.counts)
    } secondary: {
      videoList(contents, filters: false, home: home)
    }
    .navigationTitle(home ? "" : "Library")
    .navigationBarTitleDisplayMode(home ? .inline : .automatic)
    .toolbarBackground(home ? .hidden : .automatic, for: .navigationBar)
    .toolbar {
      if home {
        if #available(iOS 26, *) {
          ToolbarItem(placement: .navigationBarLeading) { brand }
            .sharedBackgroundVisibility(.hidden)
        } else {
          ToolbarItem(placement: .navigationBarLeading) { brand }
        }
      } else if !store.media.isEmpty {
        ToolbarItem(placement: .navigationBarLeading) {
          Button { folder = "all"; browsing = false } label: {
            Label("Back", systemImage: "chevron.backward")
          }.accessibilityIdentifier("library.home")
        }
      }
      ToolbarItemGroup(placement: .navigationBarTrailing) {
        if !store.media.isEmpty {
          Button { searching = true } label: { Label("Search videos", systemImage: "magnifyingglass") }
            .accessibilityIdentifier("library.search")
        }
        if home {
          Button { browsing = true } label: { Label("Manage library", systemImage: "folder") }
            .accessibilityIdentifier("library.catalog")
        }
        Menu {
          Button { picking = true } label: { Label("Import video", systemImage: "film") }
            .accessibilityIdentifier("library.import")
          Button { creatingSeries = true } label: { Label("New series", systemImage: "rectangle.stack.badge.plus") }
            .accessibilityIdentifier("library.newSeries")
          Button { editFolder() } label: { Label("New folder", systemImage: "folder.badge.plus") }
        } label: {
          Label("Add to library", systemImage: "plus")
        }.accessibilityIdentifier("library.add")
      }
    }
  }

  private func editFolder(_ item: Record? = nil, filing: String? = nil) {
    folderID = item?.identifier ?? ""
    name = item?.s("title") ?? ""
    filingID = filing
    editingFolder = true
  }

  @ViewBuilder private func videoList(_ contents: LibraryContents, filters: Bool, home: Bool) -> some View {
    if home {
      let all = folder == "all" ? contents : LibraryContents(store.media, folder: "all", search: "", series: series)
      LibrarySpotlight(contents: all, folder: $folder, folders: folders, grid: contents,
                       episodes: { selected = $0 }) { item, style in
        card(item, all, style: style)
      }
    } else {
      catalog(contents, filters: filters)
    }
  }

  private func catalog(_ contents: LibraryContents, filters: Bool) -> some View {
    GeometryReader { proxy in
      VStack(spacing: 0) {
        if filters {
          FolderFilter(selection: $folder, folders: folders,
                       rename: { editFolder($0) }, remove: { deletingFolder = true })
        }
        if !contents.isEmpty {
          videoGrid(contents, width: proxy.size.width)
        } else if folder == "all" || !hasFilters {
          welcome
        } else {
          emptySelection
        }
      }
    }
  }

  private func videoGrid(_ contents: LibraryContents, width: CGFloat) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        if !contents.inProgress.isEmpty {
          Text("Continue watching").font(.title3.bold()).padding(.horizontal, 16)
          ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
              ForEach(contents.inProgress, id: \.collectionID) { item in
                card(item, contents, style: .resume)
                  .frame(width: min(352, max(1, width - 32) * (contents.inProgress.count == 1 ? 1 : 0.8)))
              }
            }.padding(.horizontal, 16)
          }
        }
        if contents.showGrid {
          if !contents.inProgress.isEmpty {
            Text("All videos").font(.title3.bold()).padding(.horizontal, 16)
          }
          let columns = [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : 148),
                                  spacing: 12, alignment: .top)]
          LazyVGrid(columns: columns, spacing: 12) {
            ForEach(contents.emptySeries, id: \.identifier) { show in
              EmptySeriesCard(show: show) { selected = show.identifier }
            }
            ForEach(contents.videos, id: \.collectionID) { item in
              card(item, contents, style: .grid)
            }
          }.padding(.horizontal, 16)
        }
      }.padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
    }
    .scrollDismissesKeyboard(.interactively)
    .id(folder)
  }

  private func card(_ item: Record, _ contents: LibraryContents, style: LibraryVideoRow.Style) -> some View {
    LibraryVideoRow(item: item, cover: contents.cover(for: item),
                    count: contents.episodes[item.collectionID]?.count ?? 1, style: style,
                    episodes: { selected = item.collectionID }, add: { adding = item },
                    move: { moving = item }, remove: { removing = item })
  }

  private var emptySelection: some View {
    let favorites = folder == "favorites"
    let icon = favorites ? "star" : (folder.isEmpty ? "tray" : "folder")
    let title: LocalizedStringKey = favorites ? "No favorites yet" :
      (folder.isEmpty ? "No unfiled videos" : "This folder is empty")
    return GeometryReader { frame in
      ScrollView {
        VStack(spacing: 12) {
          if frame.size.height >= 280 {
            Image(systemName: icon).font(.system(size: 38, weight: .medium))
              .foregroundStyle(.tint).frame(width: 80, height: 80)
              .background(Color.accentColor.opacity(0.1), in: Circle())
              .accessibilityHidden(true).padding(.bottom, 6)
          }
          Text(title).font(.title2.bold())
          if !folder.isEmpty {
            let hint: LocalizedStringKey = favorites ? "Tap the star on a cover to save a video or series." :
              "Use the video menu to move videos here."
            Text(hint).foregroundStyle(.secondary)
          }
          Button("View all videos") { folder = "all" }
            .controlSize(.large).buttonStyle(.bordered).buttonBorderShape(.capsule)
            .padding(.top, 8).accessibilityIdentifier("library.showAll")
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 380).padding(20)
        .frame(maxWidth: .infinity, minHeight: frame.size.height)
      }.scrollBounceBehavior(.basedOnSize)
    }
  }

  private func folderList(_ counts: [String: Int]) -> some View {
    List {
      Section {
        folderRow("all", AppLanguage.text("All videos"), "play.rectangle", counts)
        folderRow("favorites", AppLanguage.text("Favorites"), "star", counts)
        folderRow("", AppLanguage.text("Unfiled"), "tray", counts)
      }
      if !folders.isEmpty {
        Section("Folders") {
          ForEach(folders, id: \.identifier) { item in
            folderRow(item.identifier, item.s("title"), "folder", counts, item)
          }
        }
      }
    }
  }

  private func folderRow(_ id: String, _ title: String, _ icon: String, _ counts: [String: Int],
                         _ item: Record? = nil) -> some View {
    HStack {
      Button { folder = id } label: {
        HStack {
          Label(title, systemImage: icon).foregroundStyle(.primary, Color.accentColor)
            .lineLimit(2)
          Spacer()
          Text(String(counts[id, default: 0])).monospacedDigit().foregroundStyle(.secondary)
          if folder == id { Image(systemName: "checkmark").foregroundStyle(.tint) }
        }
        .frame(minHeight: 44).contentShape(Rectangle())
      }
      .buttonStyle(.plain).accessibilityAddTraits(folder == id ? .isSelected : [])
      if let item, folder == id {
        FolderOptions(rename: { editFolder(item) }, remove: { deletingFolder = true })
      }
    }
  }

  private var welcome: some View {
    ViewThatFits(in: .vertical) {
      welcomeContent(logoHeight: 116)
      welcomeContent(logoHeight: 72)
      ScrollView { welcomeContent(logoHeight: 0) }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func welcomeContent(logoHeight: CGFloat) -> some View {
    VStack(spacing: 12) {
      if logoHeight > 0 {
        KotoliaLogo(height: logoHeight).padding(.bottom, 6)
      }
      Text("No videos yet").font(.title2.bold())
      Text("Open a video to create bilingual subtitles").foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Button { picking = true } label: {
        Label("Open video", systemImage: "folder").font(.headline)
          .frame(minWidth: 160, minHeight: 26)
      }
      .controlSize(.large).buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
      .padding(.top, 12).accessibilityIdentifier("library.openVideo")
      Button(action: openBrowser) {
        Label("Open a link", systemImage: "globe").frame(minHeight: 44)
      }.accessibilityIdentifier("library.openLink")
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .padding(20)
  }
}
