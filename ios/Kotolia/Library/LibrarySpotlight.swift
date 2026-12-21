import SwiftUI

struct LibrarySpotlight<Card: View>: View {
  let contents: LibraryContents
  @Binding var folder: String
  let folders: [Record]
  let grid: LibraryContents
  let episodes: (String) -> Void
  @ViewBuilder let card: (Record, LibraryVideoRow.Style) -> Card
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dynamicTypeSize) private var typeSize
  @AppStorage("librarySort") private var sort = LibrarySort.added
  @State private var selection: String?
  @State private var coverPosition = CoverPosition()
  private let background = Color(uiColor: .systemGroupedBackground)

  var body: some View {
    let items = contents.featured
    if let item = items.first(where: { $0.collectionID == selection }) ?? items.first {
      GeometryReader { proxy in
        let top = proxy.safeAreaInsets.top
        let height = min(proxy.size.width * 0.84, max(190, (proxy.size.height + top) * 0.42))
        let scroll = ScrollView {
          VStack(spacing: 0) {
            TabView(selection: Binding(get: { item.collectionID }, set: { selection = $0 })) {
              ForEach(items, id: \.collectionID) { video in
                Button { play(video) } label: {
                  VideoCover(item: contents.cover(for: video), expanded: true, featured: true)
                    .frame(width: proxy.size.width, height: height).clipped()
                    .overlay {
                      if video.isEpisode { SeriesArtwork(id: video.collectionID, featured: true) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(video.displayTitle)
                .accessibilityHint("Play")
                .accessibilityIdentifier("library.featuredCover")
                .tag(video.collectionID)
              }
            }
            .opacity(store.openingCover?.source === coverPosition ? 0 : 1)
            .tabViewStyle(.page(indexDisplayMode: .never))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { coverPosition.frame = $0 }
            .frame(height: height)
            .overlay {
              LinearGradient(stops: [
                .init(color: background.opacity(0.78), location: 0),
                .init(color: background.opacity(0.56), location: 0.22),
                .init(color: background.opacity(0), location: 0.42),
                .init(color: background.opacity(0), location: 0.76),
                .init(color: background, location: 1)
              ], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
              if items.count > 1 {
                HStack(spacing: 6) {
                  ForEach(items, id: \.collectionID) { page in
                    Circle().fill(page.collectionID == item.collectionID ? Color.primary : Color.secondary.opacity(0.4))
                      .frame(width: 6, height: 6)
                  }
                }.padding(.bottom, 8).accessibilityHidden(true).allowsHitTesting(false)
              }
            }
            card(item, .featured).id(item.identifier).padding(.top, 4)
              .padding(.leading, 16).padding(.trailing, 10).frame(maxWidth: 760)
            shelf.padding(.horizontal, 16).padding(.top, 12).frame(maxWidth: 760)
          }
          .frame(maxWidth: .infinity).padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .ignoresSafeArea(edges: .top)
        if #available(iOS 26, *) {
          scroll.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
          scroll
        }
      }
    }
  }

  private func play(_ video: Record) {
    var target = video
    if video.n("duration") > 0 && video.n("position") >= video.n("duration") {
      target["position"] = 0
    }
    store.openMedia(target, opening: VideoCover.opening(contents.cover(for: video), revision: store.coverRevision,
                                                       position: coverPosition, featured: true))
  }

  private var filterTitle: String {
    switch folder {
    case "all": return AppLanguage.text("Video library")
    case "favorites": return AppLanguage.text("Favorites")
    case "": return AppLanguage.text("Unfiled")
    default: return folders.first { $0.identifier == folder }?.s("title") ?? AppLanguage.text("Video library")
    }
  }

  private var shelf: some View {
    VStack(spacing: 6) {
      HStack(spacing: 8) {
        Menu {
          Picker("Filter library", selection: $folder) {
            Label("All videos", systemImage: "play.rectangle").tag("all")
            Label("Favorites", systemImage: "star").tag("favorites")
            Label("Unfiled", systemImage: "tray").tag("")
            ForEach(folders, id: \.identifier) { group in
              Label(group.s("title"), systemImage: "folder").tag(group.identifier)
            }
          }
        } label: {
          HStack(spacing: 5) {
            Text(filterTitle).font(.title2.bold()).lineLimit(1)
            Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
          }.frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Filter library").accessibilityValue(filterTitle)
        .accessibilityIdentifier("library.scope")
        Spacer(minLength: 0)
        Menu {
          Picker("Sort by", selection: $sort) {
            ForEach(LibrarySort.allCases, id: \.self) { value in
              Text(LocalizedStringKey(value.rawValue)).tag(value)
            }
          }
        } label: {
          HStack(spacing: 5) {
            if !typeSize.isAccessibilitySize { Text(LocalizedStringKey(sort.rawValue)) }
            Image(systemName: "arrow.up.arrow.down")
          }.font(.subheadline.weight(.medium)).frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("Sort by").accessibilityValue(Text(LocalizedStringKey(sort.rawValue)))
        .accessibilityIdentifier("library.sort")
      }
      if grid.isEmpty {
        VStack(spacing: 8) {
          Text(folder == "favorites" ? "No favorites yet" : folder.isEmpty ? "No unfiled videos" : "This folder is empty")
            .font(.headline).foregroundStyle(.secondary)
          Button("View all videos") { folder = "all" }.frame(minHeight: 44)
        }.padding(.vertical, 24)
      } else {
        let columns = [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : 138), spacing: 12, alignment: .top)]
        LazyVGrid(columns: columns, spacing: 10) {
          ForEach(grid.orderedVideos(sort), id: \.collectionID) { video in
            card(video, .shelf)
          }
          ForEach(grid.emptySeries, id: \.identifier) { show in
            EmptySeriesCard(show: show, aspectRatio: 1.6) { episodes(show.identifier) }
          }
        }
      }
    }
  }
}
