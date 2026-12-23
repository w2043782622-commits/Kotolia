import SwiftUI

enum BookmarkDestination: Identifiable {
  case save(Record)
  case moveBookmark(Record)
  case moveFolder(Record)

  var id: String {
    switch self {
    case .save: return "save"
    case let .moveBookmark(entry): return "bookmark-" + entry.identifier
    case let .moveFolder(entry): return "folder-" + entry.identifier
    }
  }

  var current: String? {
    switch self {
    case .save: return nil
    case let .moveBookmark(entry): return entry.s("folder")
    case let .moveFolder(entry): return entry.s("parent")
    }
  }

  func availableFolders(_ folders: [Record]) -> [Record] {
    guard case let .moveFolder(folder) = self else { return folders }
    let children = Dictionary(grouping: folders) { $0.s("parent") }
    var excluded = Set<String>()
    var pending = [folder.identifier]
    while let id = pending.popLast() {
      if excluded.insert(id).inserted {
        pending.append(contentsOf: (children[id] ?? []).map(\.identifier))
      }
    }
    return folders.filter { !excluded.contains($0.identifier) }
  }

  @MainActor func apply(_ folder: String, in store: LibraryStore) {
    switch self {
    case let .save(entry):
      store.change("saveBookmark", ["url": entry.urlKey, "title": entry.s("title"), "folder": folder])
    case let .moveBookmark(entry):
      store.change("moveBookmark", ["id": entry.identifier, "folder": folder])
    case let .moveFolder(entry):
      store.change("moveBookmarkFolder", ["id": entry.identifier, "parent": folder])
    }
  }
}

struct BookmarkDestinations: View {
  let destination: BookmarkDestination
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dismiss) private var dismiss
  @State private var filter = ""

  private var rootTitle: String {
    if case .moveFolder = destination { return AppLanguage.text("Bookmarks") }
    return AppLanguage.text("Unfiled")
  }

  var body: some View {
    let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
    let folders = destination.availableFolders(store.state.list("bookmarkFolders"))
      .filter { query.isEmpty || $0.s("path").localizedCaseInsensitiveContains(query) }
      .sorted { $0.s("path").localizedStandardCompare($1.s("path")) == .orderedAscending }
    NavigationStack {
      PageList {
        if query.isEmpty || rootTitle.localizedCaseInsensitiveContains(query) {
          row("", title: rootTitle)
        }
        ForEach(folders, id: \.identifier) { folder in
          row(folder.identifier, title: folder.s("path"))
        }
      }
      .navigationTitle(destination.current == nil ? AppLanguage.text("Bookmark in") : AppLanguage.text("Move to folder"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
      .searchable(text: $filter, prompt: "Search folders")
    }
    .presentationDetents([.medium, .large])
  }

  private func row(_ id: String, title: String) -> some View {
    Button {
      dismiss()
      destination.apply(id, in: store)
    } label: {
      HStack {
        Image(systemName: id.isEmpty ? "bookmark" : "folder.fill").frame(width: 28)
        Text(title).foregroundStyle(.primary).multilineTextAlignment(.leading)
        Spacer()
        if destination.current == id { Image(systemName: "checkmark") }
      }.frame(minHeight: 44).contentShape(Rectangle())
    }
    .disabled(destination.current == id)
    .accessibilityAddTraits(destination.current == id ? .isSelected : [])
  }
}

extension Dictionary where Key == String, Value == Any {
  var urlKey: String { s("url") }
}
