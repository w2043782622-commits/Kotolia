import SwiftUI

/// From this many libraries on, a server opens with an index of them instead of one row after another.
let manyLibraries = 5

/// A library shown by one of its own scenes, with its name set over it like a title card.
private struct CategoryTile: View {
  @ObservedObject var library: RemoteLibrary
  var large = false
  @EnvironmentObject private var store: LibraryStore
  @State private var tone = Ambient()

  var body: some View {
    let name = library.folder.s("Title")
    let picture = library.face.map { RemoteTitle.standIn(library.server, $0, wide: true) }
    Color.clear.overlay {
      if let picture { VideoCover(item: picture, expanded: true, featured: true).transition(.opacity) }
      else { LinearGradient(colors: Palette.inks(for: name), startPoint: .topLeading, endPoint: .bottomTrailing) }
    }
    .overlay {
      LinearGradient(stops: [.init(color: .clear, location: 0.2), .init(color: tone.shade.opacity(0.86), location: 1)],
                     startPoint: .top, endPoint: .bottom)
    }
    .overlay(alignment: .bottom) {
      HStack(alignment: .lastTextBaseline) {
        Text(name).font(large ? .title.weight(.heavy) : .title3.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.7)
        Spacer(minLength: 8)
        if library.total > 0 { Text(verbatim: String(library.total)).font(.footnote.weight(.semibold).monospacedDigit()).opacity(0.8) }
      }.foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 12)
    }
    .animation(.easeOut(duration: 0.26), value: picture == nil)
    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).contentShape(Rectangle())
    .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityAddTraits(.isButton)
    .task { await library.peek() }
    .task(id: picture?.identifier) {
      if let picture, let next = await VideoCover.tone(picture, revision: store.coverRevision) { tone = next }
    }
  }
}

/// The index of a server with many libraries. Tiles read one title each, and only once they are seen.
struct CategoryDeck: View {
  let shelf: RemoteShelf
  let all: () -> Void
  let open: (Record) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      RailHeading(title: AppLanguage.text("Categories"), action: all).accessibilityIdentifier("server.categories")
      ScrollView(.horizontal, showsIndicators: false) {
        LazyHStack(spacing: 10) {
          ForEach(shelf.libraries) { library in
            Button { open(library.folder) } label: { CategoryTile(library: library).frame(width: 196, height: 122) }.buttonStyle(PressStyle())
          }
        }.padding(.horizontal, 20)
      }
    }.padding(.bottom, 20)
  }
}

/// Every library of a server hung on one wall, tall beside low, with a wide one here and there.
struct CategoryGallery: View {
  @EnvironmentObject private var remote: RemoteShelves
  let server: String
  let open: (MediaServer, Record) -> Void
  private let gap = 12.0

  /// The tiles between two wide ones. Their lanes start and end together.
  private struct Band: Identifiable {
    var lanes: [[(library: RemoteLibrary, tile: WallTile)]]
    var wide: (library: RemoteLibrary, tile: WallTile)?
    let id: Int
  }

  private func bands(_ libraries: [RemoteLibrary], _ lanes: Int, _ width: Double) -> [Band] {
    let tiles = CategoryWall.arrange(libraries.map { $0.folder.s("ID") }, lanes: lanes, width: width, gap: gap, drop: 56)
    let empty = Array(repeating: [(library: RemoteLibrary, tile: WallTile)](), count: lanes)
    var bands = [Band(lanes: empty, id: 0)]
    for (library, tile) in zip(libraries, tiles) {
      if tile.wide {
        bands[bands.count - 1].wide = (library, tile)
        bands.append(Band(lanes: empty, id: bands.count))
      } else { bands[bands.count - 1].lanes[tile.lane].append((library, tile)) }
    }
    return bands.filter { $0.wide != nil || $0.lanes.contains { !$0.isEmpty } }
  }

  var body: some View {
    let shelf = remote.shelves.first { $0.id == server }
    GeometryReader { proxy in
      let lanes = min(5, max(2, Int(proxy.size.width / 190)))
      let width = max(1, (proxy.size.width - 40 - gap * Double(lanes - 1)) / Double(lanes))
      ScrollView {
        LazyVStack(spacing: gap) {
          ForEach(bands(shelf?.libraries ?? [], lanes, width)) { band in
            VStack(spacing: gap) {
              HStack(alignment: .top, spacing: gap) {
                ForEach(0 ..< lanes, id: \.self) { lane in
                  VStack(spacing: gap) {
                    ForEach(band.lanes[lane], id: \.library.id) { tile($0.library, width, $0.tile, large: $0.tile.height > width * 1.1) }
                  }.padding(.top, band.id == 0 && lane % 2 == 1 ? 56 : 0).frame(width: width)
                }
              }
              if let wide = band.wide { tile(wide.library, proxy.size.width - 40, wide.tile, large: true) }
            }
          }
        }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
      }
    }
    .background(Palette.background.ignoresSafeArea())
    .navigationTitle("Categories").navigationBarTitleDisplayMode(.inline)
  }

  private func tile(_ library: RemoteLibrary, _ width: Double, _ tile: WallTile, large: Bool) -> some View {
    Button { open(library.server, library.folder) } label: {
      CategoryTile(library: library, large: large).frame(width: width, height: tile.height)
    }.buttonStyle(PressStyle())
  }
}
