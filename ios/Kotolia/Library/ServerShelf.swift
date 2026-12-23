import SwiftUI

struct RailHeading: View {
  let title: String
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Text(title).font(.title2.bold()).lineLimit(1)
        Image(systemName: "chevron.forward").font(.subheadline.bold()).foregroundStyle(.secondary)
      }.frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).padding(.horizontal, 20).accessibilityAddTraits(.isHeader)
  }
}

private struct ShelfFailure: View {
  let message: String
  let retry: () -> Void
  var body: some View {
    HStack {
      Text(message).font(.subheadline).foregroundStyle(.secondary)
      Spacer(minLength: 8)
      Button("Try again", action: retry)
    }.padding(16).background(Palette.surface.opacity(0.8), in: RoundedRectangle(cornerRadius: 16)).padding(.horizontal, 20)
  }
}

/// Without titles yet, empty frames hold the place.
private struct PosterRow: View {
  let server: MediaServer
  let titles: [Record]?
  let open: (Record) -> Void

  var body: some View {
    let catalog = server.isCatalog
    ScrollView(.horizontal, showsIndicators: false) {
      LazyHStack(alignment: .top, spacing: 10) {
        if let titles {
          ForEach(titles, id: \.remoteID) { item in
            let wide = item.s("Poster").isEmpty
            Button { open(item) } label: { ServerPoster(server: server, item: item, wide: wide) }
              .buttonStyle(PressStyle()).frame(width: wide ? 172 : 118)
          }
        } else {
          ForEach(0 ..< 4, id: \.self) { _ in
            RoundedRectangle(cornerRadius: 14).fill(Palette.surface.opacity(0.6)).frame(width: catalog ? 118 : 172, height: catalog ? 177 : 108)
          }
        }
      }.padding(.horizontal, 20)
    }
  }
}

/// One server's titles on the library's front page.
struct RemoteRail: View {
  @EnvironmentObject private var remote: RemoteShelves
  let shelf: RemoteShelf
  let all: () -> Void
  let open: (Record) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      RailHeading(title: shelf.server.name, action: all)
      if !shelf.error.isEmpty { ShelfFailure(message: shelf.error) { remote.refresh(retry: shelf.id) } }
      else if shelf.items.isEmpty && !shelf.loading {
        Text("No videos in this folder").foregroundStyle(.secondary).padding(.horizontal, 20)
      } else { PosterRow(server: shelf.server, titles: shelf.items.isEmpty ? nil : shelf.items, open: open) }
    }.padding(.bottom, 18)
  }
}

private struct LibraryRail: View {
  @ObservedObject var library: RemoteLibrary
  let open: (Record) -> Void

  var body: some View {
    if library.titles?.isEmpty != true {
      VStack(alignment: .leading, spacing: 10) {
        RailHeading(title: library.folder.s("Title")) { open(library.folder) }
        if !library.error.isEmpty && library.titles == nil { ShelfFailure(message: library.error) { Task { await library.open() } } }
        else { PosterRow(server: library.server, titles: library.titles.map { Array($0.prefix(18)) }, open: open) }
      }.padding(.bottom, 18).task { await library.open() }
    }
  }
}

/// A media server's front page: an index of its libraries, some of them as rows, and then everything on it.
struct ServerHome: View {
  let shelf: RemoteShelf
  let index: () -> Void
  let open: (Record) -> Void

  var body: some View {
    let many = shelf.libraries.count >= manyLibraries
    LazyVStack(alignment: .leading, spacing: 0) {
      if many { CategoryDeck(shelf: shelf, all: index, open: open) }
      // The index already leads to every library, so only a few of them also get a row.
      ForEach(many ? Array(shelf.libraries.prefix(4)) : shelf.libraries) { LibraryRail(library: $0, open: open) }
      if let wall = shelf.wall { TitleWall(wall: wall, server: shelf.server, open: open) }
    }
  }
}

/// Below the libraries, everything on the server keeps coming for as long as one scrolls.
private struct TitleWall: View {
  @ObservedObject var wall: RemoteWall
  let server: MediaServer
  let open: (Record) -> Void

  var body: some View {
    if wall.worthwhile(3) {
      VStack(alignment: .leading, spacing: 14) {
        Text("All titles").font(.title2.bold()).accessibilityAddTraits(.isHeader)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 102), spacing: 10, alignment: .top)], spacing: 18) {
          ForEach(Array(wall.rows.enumerated()), id: \.element.remoteID) { index, item in
            Button { open(item) } label: { ServerPoster(server: server, item: item, wide: false) }.buttonStyle(PressStyle())
              // Start reading a few rows early, so scrolling does not run into the end.
              .task { if index == wall.rows.count - 9 { await wall.more() } }
          }
        }
        if !wall.ended {
          LazyVStack {
            if wall.error.isEmpty { ProgressView().task(id: wall.rows.count) { await wall.more() } }
            else {
              Text(wall.error).foregroundStyle(.secondary).multilineTextAlignment(.center)
              Button("Try again") { Task { await wall.more() } }.frame(minHeight: 44)
            }
          }.frame(maxWidth: .infinity).padding(.vertical, 12)
        }
      }.padding(.horizontal, 20).padding(.top, 6)
    }
  }
}

/// A share's front page: folders and films side by side.
struct ShareHome: View {
  @ObservedObject var level: FolderLevel
  let open: (Record) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(level.title).font(.title2.bold()).lineLimit(1).accessibilityAddTraits(.isHeader)
        Spacer(minLength: 0)
        Button { Task { await level.reload() } } label: {
          Label("Reload", systemImage: "arrow.clockwise").labelStyle(.iconOnly).frame(width: 44, height: 44)
        }.disabled(level.loading).buttonStyle(.plain)
      }
      FolderTitles(level: level, open: open)
    }.padding(.horizontal, 20).task { await level.open() }
  }
}

struct ServerPoster: View {
  @EnvironmentObject private var store: LibraryStore
  let server: MediaServer
  let item: Record
  let wide: Bool
  /// The path above already names the show, so its episodes need not repeat it.
  var known = Set<String>()

  var body: some View {
    let file = server.isCatalog ? nil : item.fileTitle
    let named = item.titleDetail.components(separatedBy: "  ·  ").filter { !known.contains($0) }.joined(separator: "  ·  ")
    let detail = named.isEmpty ? file?.kind ?? "" : named
    let watched = item.s("Source").isEmpty ? 0 : watchedPart(item, store.media.first { $0.s("url") == item.s("Source") })
    VStack(alignment: .leading, spacing: 3) {
      Color.clear.aspectRatio(wide ? 1.6 : 2 / 3, contentMode: .fit)
        .overlay { ServerCover(server: server, item: item) }
        .overlay(alignment: .bottom) { if watched > 0 { WatchedBar(amount: watched).padding(8) } }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).padding(.bottom, 5)
      Text(file?.name ?? item.s("Title")).font(.subheadline.weight(.semibold)).lineLimit(1)
      if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle()).accessibilityElement(children: .combine)
  }
}
