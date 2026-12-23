import SwiftUI

func episodeCount(_ count: Int) -> String {
  count == 1 ? AppLanguage.text("1 episode") : String(format: AppLanguage.text("%d episodes"), count)
}

/// A cover, its name and where it lives. Everything else is behind touch and hold.
struct ShelfCard: View {
  let item: Record
  let cover: Record
  let count: Int
  let actions: LibraryActions
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var coverPosition = CoverPosition()
  @State private var pickingCover: String?
  @State private var rename: DisplayNameEdit?

  private var badge: String? {
    if item.isEpisode { return episodeCount(count) }
    return item.n("duration") > 0 ? timeLabel(item.n("duration")) : nil
  }

  private func open() {
    if item.isEpisode { actions.episodes(item.collectionID) }
    else {
      store.openMedia(item, opening: VideoCover.opening(cover, revision: store.coverRevision, position: coverPosition))
    }
  }

  var body: some View {
    Button(action: open) {
      VStack(alignment: .leading, spacing: 3) {
        VideoCover(item: cover, expanded: true, aspectRatio: 1.6)
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { coverPosition.frame = $0 }
          .overlay { if item.isEpisode { SeriesArtwork(id: item.collectionID) } }
          .overlay(alignment: .topTrailing) {
            if let badge {
              Text(badge).font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 4).background(.black.opacity(0.55), in: Capsule()).padding(8)
            }
          }
          .overlay(alignment: .bottom) { if item.watched > 0 { WatchedBar(amount: item.watched).padding(9) } }
          .padding(.bottom, 5)
        Text(item.displayTitle).font(.subheadline.weight(.semibold))
          .lineLimit(typeSize.isAccessibilitySize ? nil : 1).multilineTextAlignment(.leading)
        SourceLabel(video: item).font(.caption).foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 16, style: .continuous))
    .contextMenu {
      if item.isEpisode {
        Button { actions.episodes(item.collectionID) } label: { Label("Episodes", systemImage: "list.bullet") }
        FavoriteAction(item: item)
      } else { VideoActions(item: item, actions: actions, picking: $pickingCover, rename: $rename) }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel([item.displayTitle, badge].compactMap { $0 }.joined(separator: ", "))
    .accessibilityHint(item.isEpisode ? "Episodes" : "Play").accessibilityAddTraits(.isButton)
    .accessibilityIdentifier("library.shelfCover")
    .opacity(store.openingCover?.source === coverPosition ? 0 : 1)
    .coverPicker($pickingCover).renameDisplay($rename, store: store)
  }
}

struct FavoriteAction: View {
  let item: Record
  @EnvironmentObject private var store: LibraryStore
  var body: some View {
    let starred = item.n("favorite") == 1
    let title = item.isEpisode
      ? starred ? AppLanguage.text("Remove series from favorites") : AppLanguage.text("Add series to favorites")
      : starred ? AppLanguage.text("Remove from favorites") : AppLanguage.text("Add to favorites")
    Button { store.change("favorite", ["id": item.identifier]) } label: {
      Label(title, systemImage: starred ? "star.slash" : "star")
    }
  }
}

struct VideoActions: View {
  let item: Record
  let actions: LibraryActions
  @Binding var picking: String?
  @Binding var rename: DisplayNameEdit?

  var body: some View {
    FavoriteAction(item: item)
    Button { rename = DisplayNameEdit(item) } label: { Label("Rename", systemImage: "pencil") }
    CoverActions(id: item.identifier, picking: $picking)
    Button { actions.add(item) } label: { Label("Add to series", systemImage: "rectangle.stack.badge.plus") }
      .accessibilityIdentifier("library.addToSeries")
    Button { actions.move(item) } label: { Label("Move to folder", systemImage: "folder") }
    Divider()
    Button(role: .destructive) { actions.remove(item) } label: { Label("Remove", systemImage: "trash") }
  }
}

struct EmptySeriesCard: View {
  let show: Record
  let open: () -> Void
  @EnvironmentObject private var store: LibraryStore

  var body: some View {
    let favorite = show.n("favorite") == 1
    Button(action: open) {
      VStack(alignment: .leading, spacing: 3) {
        TitleCover(title: show.s("title")).aspectRatio(1.6, contentMode: .fit)
          .overlay { SeriesArtwork(id: show.identifier) }
          .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).padding(.bottom, 5)
        Text(show.s("title")).font(.subheadline.weight(.semibold)).lineLimit(1)
        Text("No episodes yet").font(.caption).foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
    .buttonStyle(PressStyle()).accessibilityElement(children: .combine)
    .contextMenu {
      Button { store.change("seriesFavorite", ["id": show.identifier]) } label: {
        Label(favorite ? "Remove series from favorites" : "Add series to favorites", systemImage: favorite ? "star.slash" : "star")
      }
    }
  }
}
