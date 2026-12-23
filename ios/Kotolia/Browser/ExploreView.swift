import SwiftUI

enum ExploreRoute: Hashable {
  case bookmarks, history, playback, folder(String)
}

struct ExploreView: View {
  @EnvironmentObject private var store: LibraryStore
  @Binding var path: [ExploreRoute]
  var currentPage: URL?
  var openInBrowser: ((URL) -> Void)?
  @State private var input = ""
  @State private var switching = false

  private func visit(_ link: URL) {
    input = ""
    if link.isVideo {
      store.watch(link, link.lastPathComponent)
    } else if let openInBrowser {
      openInBrowser(link)
    } else {
      store.openTab(link)
    }
  }

  /// One row of sites. The rest stay with the bookmarks.
  @ViewBuilder private var shortcuts: some View {
    let favorites = store.state.list("bookmarks").filter { !store.hiddenBookmarks.contains($0.identifier) }.prefix(4)
    if !favorites.isEmpty {
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: 4)) {
        ForEach(Array(favorites), id: \.identifier) { entry in
          if let url = URL(string: entry.s("url")) {
            let name = entry.s("title").isEmpty ? url.host ?? "" : entry.s("title")
            Button { visit(url) } label: {
              VStack(spacing: 8) {
                SiteTile(url: url, name: name, size: 56)
                Text(verbatim: name).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
              }.frame(maxWidth: .infinity).contentShape(Rectangle())
            }.buttonStyle(PressStyle(scale: 0.92))
              .contextMenu {
                Button { store.hiddenBookmarks.insert(entry.identifier) } label: {
                  Label("Remove from start page", systemImage: "minus.circle")
                }
                Text("The page will stay in Bookmarks.")
              }
          }
        }
      }
    }
  }

  private func home(shortcutsVisible: Bool) -> some View {
    GeometryReader { frame in
      let height = frame.size.height
      let mascot = min(142, height - 100)
      let typing = !input.trimmingCharacters(in: .whitespaces).isEmpty
      // The mascot and the field sit at the optical centre and make way for matches while typing.
      let top = typing || height < 480 ? 12 : height * 0.22
      ScrollView {
        VStack(spacing: 0) {
          MascotField(height: mascot) {
            AddressField(input: $input, allowsSearch: true, open: visit)
              .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 6)
              .background(Palette.field, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
              .shadow(color: Palette.night.opacity(0.1), radius: 16, y: 6)
          }
          .background(alignment: .top) {
            if mascot >= 60 { Moon(radius: mascot * 1.02).offset(y: mascot * 0.56 - mascot * 1.938) }
          }
          if typing {
            VStack(spacing: 0) {
              ForEach(store.suggestions(input), id: \.urlKey) { SuggestionRow(row: $0, open: visit) }
            }.padding(.horizontal, 10).padding(.top, 14)
          } else if shortcutsVisible { shortcuts.padding(.top, 30) }
        }
        .padding(.horizontal, 20).padding(.top, top).padding(.bottom, 24)
        .frame(maxWidth: 560).frame(maxWidth: .infinity)
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: typing)
      }.scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
    }
    .overlay(alignment: .topTrailing) { menu.padding(.trailing, 10) }
    .sheet(isPresented: $switching) { TabSwitcher() }
  }

  private var menu: some View {
    ExploreMenu(showsTabs: openInBrowser == nil, tabs: { switching = true }) { path.append($0) }
  }

  private func navigation(shortcutsOnly: Bool) -> some View {
    NavigationStack(path: $path) {
      Group {
        if shortcutsOnly {
          ScrollView { shortcuts.padding(.horizontal, 20).padding(.top, 60) }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) { menu.padding(.trailing, 10) }
        } else {
          home(shortcutsVisible: true)
        }
      }
      .background(Palette.background.ignoresSafeArea())
      .toolbar(.hidden, for: .navigationBar)
      .navigationDestination(for: ExploreRoute.self) { route in
        if route == .playback { PlaybackHistory() }
        else { ExploreCollection(route: route, currentPage: currentPage, visit: visit) }
      }
    }
  }

  var body: some View {
    GeometryReader { frame in
      if #available(iOS 27.1, *), openInBrowser == nil, frame.activeDivision != nil {
        ArrangementView {
          home(shortcutsVisible: false)
        } secondary: {
          navigation(shortcutsOnly: true)
        }.arrangementViewStyle(.split)
      } else {
        navigation(shortcutsOnly: false)
      }
    }
    .background(Palette.background.ignoresSafeArea())
  }
}

struct ExploreCollection: View {
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  let route: ExploreRoute
  let currentPage: URL?
  let visit: (URL) -> Void
  @State private var renameSite: DisplayNameEdit?
  @State private var confirm = false
  @State private var editingFolder: String?
  @State private var name = ""
  @State private var deleting = false
  @State private var destination: BookmarkDestination?
  private var folders: [Record] { store.state.list("bookmarkFolders") }
  private var bookmarks: [Record] { store.state.list("bookmarks") }
  private var recent: [Record] { store.state.list("history") }
  private var folder: String {
    if case let .folder(id) = route { return id }
    return ""
  }
  private var currentFolder: Record? { folders.first { $0.identifier == folder } }
  private var title: String {
    if route == .history { return AppLanguage.text("Recent pages") }
    return currentFolder?.s("title") ?? AppLanguage.text("Bookmarks")
  }

  private var bookmarkList: some View {
    let children = folders.filter { $0.s("parent") == folder }
    return PageList {
      if !children.isEmpty {
        let counts = Dictionary(grouping: bookmarks) { $0.s("folder") }.mapValues { $0.count }
        let subfolderCounts = Dictionary(grouping: folders) { $0.s("parent") }.mapValues { $0.count }
        Section {
          ForEach(children, id: \.identifier) { item in
            NavigationLink(value: ExploreRoute.folder(item.identifier)) {
              HStack {
                Image(systemName: "folder.fill").foregroundStyle(.tint).frame(width: 28)
                Text(item.s("title")).lineLimit(2)
                Spacer()
                Text(String(counts[item.identifier, default: 0] + subfolderCounts[item.identifier, default: 0]))
                  .foregroundStyle(.secondary)
              }.frame(minHeight: 36)
            }
          }
        }
      }
      let visible = bookmarks.filter { $0.s("folder") == folder }
      if !visible.isEmpty {
        Section {
          ForEach(visible, id: \.identifier) { row in siteRow(row, saved: row) }
        } header: {
          if folder.isEmpty && !children.isEmpty { Text("Unfiled") }
        }
      } else if children.isEmpty {
        Text(bookmarks.isEmpty
          ? AppLanguage.text("Open a page, then use the More menu to bookmark it.")
          : AppLanguage.text("No bookmarks here yet"))
          .font(.subheadline).foregroundStyle(.secondary)
      }
    }
  }

  /// Recent pages in the order they were read, under the day they were read on.
  private var days: [(day: Date, title: String, rows: [Record])] {
    let style = DateFormatter()
    style.locale = locale
    style.dateStyle = .long
    style.timeStyle = .none
    style.doesRelativeDateFormatting = true
    let groups = Dictionary(grouping: recent) { Calendar.current.startOfDay(for: $0.visited) }
    return groups.keys.sorted(by: >).map { ($0, style.string(from: $0), groups[$0] ?? []) }
  }

  private var historyList: some View {
    PageList {
      if recent.isEmpty { Text("No recent pages").foregroundStyle(.secondary) }
      let byURL = Dictionary(bookmarks.map { ($0.urlKey, $0) }, uniquingKeysWith: { first, _ in first })
      ForEach(days, id: \.day) { group in
        Section {
          ForEach(group.rows, id: \.urlKey) { row in siteRow(row, saved: byURL[row.urlKey]) }
        } header: {
          Text(verbatim: group.title).font(.headline).foregroundStyle(.primary).textCase(nil)
        }
      }
    }
  }

  @ViewBuilder private var actions: some View {
    switch route {
    case .playback: EmptyView()
    case .history:
      if !recent.isEmpty {
        Button { confirm = true } label: { Label("Clear history", systemImage: "trash") }
          .confirmationDialog("clear_browsing_history", isPresented: $confirm, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { store.change("clearHistory") }
          }
      }
    case .bookmarks, .folder:
      Button { name = ""; editingFolder = "" } label: {
        Label("New bookmark folder", systemImage: "folder.badge.plus")
      }
      .accessibilityIdentifier("bookmarks.newFolder")
      if let currentFolder {
        Menu {
          Button("Rename") { name = title; editingFolder = folder }
          let move = BookmarkDestination.moveFolder(currentFolder)
          if !currentFolder.s("parent").isEmpty || !move.availableFolders(folders).isEmpty {
            Button("Move to folder") { destination = move }
          }
          Button("Delete folder", role: .destructive) { deleting = true }
        } label: {
          Label("Folder options", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("bookmarks.folderOptions")
      }
    }
  }

  var body: some View {
    Group {
      if route == .history { historyList } else { bookmarkList }
    }
    .navigationTitle(title)
    .renameDisplay($renameSite, store: store, bookmark: true)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar)
    .toolbar { ToolbarItemGroup(placement: .topBarTrailing) { actions } }
    .sheet(item: $destination) { BookmarkDestinations(destination: $0) }
    .onChange(of: currentFolder?.s("parent")) { _ in
      // A successful move or deletion invalidates just the last navigation step.
      if !folder.isEmpty { dismiss() }
    }
    .alert(editingFolder == "" ? AppLanguage.text("New bookmark folder") : AppLanguage.text("Rename"),
           isPresented: Binding(get: { editingFolder != nil }, set: { if !$0 { editingFolder = nil } }),
           presenting: editingFolder) { id in
      TextField("Folder name", text: $name)
      Button("Save") {
        var args: Record = ["id": id, "title": name.trimmingCharacters(in: .whitespacesAndNewlines)]
        if id.isEmpty { args["parent"] = folder }
        store.change("bookmarkFolder", args)
      }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 40)
      Button("Cancel", role: .cancel) {}
    }
    .alert("Delete folder?", isPresented: $deleting) {
      Button("Delete", role: .destructive) { store.change("removeBookmarkFolder", ["id": folder]) }
      Button("Cancel", role: .cancel) {}
    } message: { Text("Bookmarks and subfolders will move up one level.") }
  }

  @ViewBuilder private func siteRow(_ row: Record, saved: Record?) -> some View {
    if let link = try? webURL(row.urlKey) {
      HStack(spacing: 8) {
        Button { visit(link) } label: {
          HStack(spacing: 10) {
            SiteTile(url: link, name: row.s("title"), size: 36)
            VStack(alignment: .leading, spacing: 4) {
              let title = row.s("title").isEmpty ? link.host ?? AppLanguage.text("Web page") : row.s("title")
              Text(title).lineLimit(2)
              if let host = link.host, title != host {
                Text(host).foregroundStyle(.secondary).font(.caption).lineLimit(1)
              }
            }
            Spacer(minLength: 0)
            if row.n("visited") > 0 {
              Text(row.visited, style: .time).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if currentPage == link {
              Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
            }
          }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(currentPage == link ? .isSelected : [])
        if let saved {
          Menu {
            if store.hiddenBookmarks.contains(saved.identifier) {
              Button("Show on start page") { store.hiddenBookmarks.remove(saved.identifier) }
            }
            Button { renameSite = DisplayNameEdit(saved) } label: { Label("Rename", systemImage: "pencil") }
            if !folders.isEmpty {
              Button("Move to folder") { destination = .moveBookmark(saved) }
            }
            Button(AppLanguage.text("Remove bookmark"), role: .destructive) { store.change("removeBookmark", ["id":saved.identifier]) }
          } label: {
            Label("Manage bookmark", systemImage: row.identifier.isEmpty ? "bookmark.fill" : "ellipsis")
              .labelStyle(.iconOnly).frame(width: 44, height: 44)
          }.buttonStyle(.borderless)
        } else {
          Button {
            if folders.isEmpty { BookmarkDestination.save(row).apply("", in: store) }
            else { destination = .save(row) }
          } label: {
            Label("Bookmark page", systemImage: "bookmark").labelStyle(.iconOnly).frame(width: 44, height: 44)
          }.buttonStyle(.borderless)
        }
      }.listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 6))
    }
  }
}

private extension Dictionary where Key == String, Value == Any {
  var visited: Date { Date(timeIntervalSince1970: Double(n("visited"))) }
}
