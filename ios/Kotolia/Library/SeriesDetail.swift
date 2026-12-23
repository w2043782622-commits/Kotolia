import SwiftUI

struct SeriesDetail: View {
  private var hasArtwork: Bool { store.seriesArtwork.contains(seriesID) }
  @State private var pickingCover: String?
  @State private var renameVideo: DisplayNameEdit?
  let seriesID: String
  @EnvironmentObject private var store: LibraryStore
  @StateObject private var write = SeriesWrite()
  @State private var sheet: Sheet?
  @State private var detaching: Record?
  @State private var removing: Record?
  @State private var dissolving = false
  @State private var tone = Ambient()
  @State private var covered = false
  @State private var facing = false
  @Environment(\.horizontalSizeClass) private var widthClass
  @Environment(\.barsBeside) private var barsBeside
  /// The bar stands on the page rather than on the picture.
  private var onPage: Bool { facing ? barsBeside : covered }

  private enum Sheet: Identifiable {
    case edit(Record), episode(Record), batch, order([Record])
    var id: String {
      switch self {
      case .edit: return "edit"
      case .episode(let item): return "episode-" + item.identifier
      case .batch: return "batch"
      case .order: return "order"
      }
    }
  }

  private var series: Record? {
    store.state.list("series").first { $0.identifier == seriesID }
  }

  private var items: [Record] {
    store.media.filter { $0.collectionID == seriesID }.sorted { $0.n("episode") < $1.n("episode") }
  }

  private var page: some View {
    GeometryReader { proxy in
      let top = proxy.safeAreaInsets.top
      let wide: CGFloat = proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing
      let limit: CGFloat = max(280, min(wide * 1.1, 560))
      let crease = proxy.crease
      let bend = (crease?.height ?? 0) / 2
      let height: CGFloat = crease.map { top + $0.midY + RisingPage.corner } ?? min(max((proxy.size.height + top) * 0.46, barsBeside ? 360 : 280), max(limit, 360))
      if let spread = proxy.spread(widthClass) {
        FacingPages(spread: spread, height: proxy.size.height, edges: proxy.safeAreaInsets, tone: tone) { stage($0, $1, true) } page: {
          ScrollView { episodes.padding(.top, 14) }
        }.onAppear { facing = true; covered = false }.onDisappear { facing = false }
      } else {
      ScrollView {
        VStack(spacing: 0) {
          stage(CGSize(width: wide, height: height), EdgeInsets(top: 0, leading: proxy.safeAreaInsets.leading, bottom: bend,
                                                              trailing: proxy.safeAreaInsets.trailing), false)
            .padding(.top, -top).padding(.leading, -proxy.safeAreaInsets.leading).padding(.trailing, -proxy.safeAreaInsets.trailing)
          episodes.padding(.top, 8 + bend)
        }
        .background(alignment: .top) {
          GeometryReader { Color.clear.preference(key: ScrollTop.self, value: $0.frame(in: .global).minY) }
        }
      }
      .onPreferenceChange(ScrollTop.self) { y in
        let edge: CGFloat = top * 2 - height + 40
        let next = y < edge
        if next != covered { withAnimation(.easeOut(duration: 0.2)) { covered = next } }
      }
      }
    }
    .background(AmbientPage(tone: tone).ignoresSafeArea())
    .task(id: (items.first?.identifier ?? "") + (series?.s("coverId") ?? "") + String(store.coverRevision)) {
      guard let cover = items.first(where: { $0.identifier == series?.s("coverId") }) ?? items.first,
            let next = await VideoCover.tone(cover, revision: store.coverRevision) else { return }
      withAnimation(.easeInOut(duration: 0.4)) { tone = next }
    }
    .toolbarBackground(covered ? .automatic : .hidden, for: .navigationBar)
    .tint(barsBeside ? .primary : onPage ? Palette.accent : .white)
    .toolbarColorScheme(barsBeside || onPage ? nil : .dark, for: .navigationBar)
  }

  private func stage(_ size: CGSize, _ edges: EdgeInsets, _ facing: Bool) -> some View {
    SeriesStage(title: series?.s("title") ?? "", id: seriesID, items: items, coverID: series?.s("coverId") ?? "",
                tone: tone, size: size, edges: edges, facing: facing) { store.openMedia($0) }
  }

  private var episodes: some View {
    LazyVStack(spacing: 4) {
      if items.isEmpty { empty } else { ForEach(items, id: \.identifier) { episodeRow($0) } }
    }.padding(.horizontal, 14).padding(.bottom, 24).frame(maxWidth: 760).tint(Palette.accent)
  }

  var body: some View {
    page
    .navigationTitle(covered ? series?.s("title") ?? AppLanguage.text("Series") : "")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if let series {
        ToolbarItemGroup(placement: .topBarTrailing) {
          favorite(series)
          Button { sheet = .batch } label: { Label("Add videos", systemImage: "plus") }
            .accessibilityIdentifier("series.addVideos")
          Menu { options(series, items: items) } label: {
            Label("Series options", systemImage: "ellipsis")
          }.accessibilityIdentifier("series.options")
        }
      }
    }
    .sheet(item: $sheet) { sheet in
      switch sheet {
      case .edit(let series): SeriesEditor(editing: series)
      case .episode(let video): SeriesPicker(video: video)
      case .batch: SeriesBatch(seriesID: seriesID)
      case .order(let items): SeriesOrder(seriesID: seriesID, items: items)
      }
    }
    .coverPicker($pickingCover)
    .renameDisplay($renameVideo, store: store)
    .alert("Dissolve this series?", isPresented: $dissolving) {
      Button("Dissolve series", role: .destructive) {
        write.run(store, "seriesDissolve", ["id": seriesID])
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Videos will be listed individually. Subtitles and playback positions are kept.")
    }
    .alert("Remove this episode from the series?", isPresented: Binding(
      get: { detaching != nil }, set: { if !$0 { detaching = nil } }
    ), presenting: detaching) { item in
      Button("Remove from series", role: .destructive) {
        write.run(store, "seriesDetach", ["id": item.identifier])
      }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("The video will stay in your library with its subtitles and playback position.")
    }
    .alert("Remove video and subtitles?", isPresented: Binding(
      get: { removing != nil }, set: { if !$0 { removing = nil } }
    ), presenting: removing) { item in
      Button("Remove", role: .destructive) { write.run(store, "delete", ["id": item.identifier]) }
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
    .seriesWriteStatus(write)
  }

  private var empty: some View {
    VStack(spacing: 14) {
      Text("No episodes yet").font(.headline)
      Button { sheet = .batch } label: {
        HStack(spacing: 6) {
          Image(systemName: "plus").accessibilityHidden(true)
          Text("Add videos")
        }
      }
      .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
      .accessibilityIdentifier("series.emptyAddVideos")
    }.frame(maxWidth: .infinity).padding(.vertical, 36)
  }

  private func favorite(_ series: Record) -> some View {
    let saved = series.n("favorite") == 1
    let title = saved ? AppLanguage.text("Remove series from favorites") : AppLanguage.text("Add series to favorites")
    return Button {
      write.run(store, "seriesFavorite", ["id": seriesID])
    } label: {
      Label(title, systemImage: saved ? "star.fill" : "star")
    }.accessibilityIdentifier("series.favorite")
  }

  @ViewBuilder private func options(_ series: Record, items: [Record]) -> some View {
    Button { sheet = .edit(series) } label: { Label("Edit series", systemImage: "pencil") }
    Button { pickingCover = seriesID } label: { Label("Choose series cover from photos", systemImage: "photo") }
    if hasArtwork {
      Button { Task { await store.updateCover(seriesID, data: nil, reset: true) } } label: {
        Label("Restore previous series cover", systemImage: "arrow.counterclockwise")
      }
    }
    if items.count > 1 {
      Button { sheet = .order(items) } label: {
        Label("Reorder episodes", systemImage: "arrow.up.arrow.down")
      }
    }
    if !hasArtwork && !series.s("coverId").isEmpty {
      Button {
        write.run(store, "series", ["id": seriesID, "coverId": ""])
      } label: { Label("Use the first episode as cover", systemImage: "photo") }
    }
    Divider()
    Button(role: .destructive) { dissolving = true } label: {
      Label("Dissolve series", systemImage: "rectangle.stack.badge.minus")
    }
  }

  private func episodeRow(_ item: Record) -> some View {
    let cover = !hasArtwork && series?.s("coverId") == item.identifier
    return HStack(spacing: 4) {
      Button { store.openMedia(item) } label: {
        SeriesVideoLabel(item: item, episode: item.n("episode"), cover: cover)
      }.buttonStyle(.plain).accessibilityHint("Play")
      Menu {
        Button { renameVideo = DisplayNameEdit(item) } label: { Label("Rename", systemImage: "pencil") }
        CoverActions(id: item.identifier, picking: $pickingCover)
        Button { sheet = .episode(item) } label: { Label("Edit episode", systemImage: "pencil") }
        if !cover {
          Button {
            write.run(store, "series", ["id": seriesID, "coverId": item.identifier]) { _ in
              if hasArtwork { Task { await store.updateCover(seriesID, data: nil, reset: true) } }
            }
          } label: { Label("Set as series cover", systemImage: "photo") }
        }
        Button { detaching = item } label: { Label("Remove from series", systemImage: "rectangle.stack.badge.minus") }
        Divider()
        Button(role: .destructive) { removing = item } label: { Label("Remove", systemImage: "trash") }
      } label: {
        Label("Video options", systemImage: "ellipsis")
          .labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(Rectangle())
      }.buttonStyle(.borderless).accessibilityIdentifier("series.episodeOptions")
    }.padding(.leading, 6).padding(.vertical, 6)
  }
}

private struct ScrollTop: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
