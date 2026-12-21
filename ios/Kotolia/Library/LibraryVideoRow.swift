import SwiftUI

struct LibraryVideoRow: View {
  let item: Record
  let cover: Record
  let count: Int
  enum Style { case grid, resume, featured, shelf }
  let style: Style
  private var resume: Bool { style == .resume }
  let episodes: () -> Void
  let add: () -> Void
  let move: () -> Void
  let remove: () -> Void
  @EnvironmentObject private var store: LibraryStore
  @State private var coverPosition = CoverPosition()
  @State private var pickingCover: String?
  @State private var rename: DisplayNameEdit?
  @Environment(\.dynamicTypeSize) private var typeSize

  private var starred: Bool { item.n("favorite") == 1 }
  private var favoriteTitle: String {
    if item.isEpisode {
      return starred ? AppLanguage.text("Remove series from favorites") : AppLanguage.text("Add series to favorites")
    }
    return starred ? AppLanguage.text("Remove from favorites") : AppLanguage.text("Add to favorites")
  }
  private var origin: String {
    if !item.s("reference").isEmpty { return AppLanguage.text("Original file") }
    switch item.s("kind") {
    case "online_stream": return AppLanguage.text("Online")
    case "downloaded": return AppLanguage.text("Downloaded")
    default: return AppLanguage.text("Local")
    }
  }
  private var position: Int { item.n("position") }
  private var duration: Int { item.n("duration") }
  private var canResume: Bool { position > 0 && (duration <= 0 || position < duration) }
  private var episodeLabel: String {
    String(format: AppLanguage.text("Episode %d"), max(1, item.n("episode")))
  }

  private var badge: String {
    if resume { return (item.isEpisode ? episodeLabel + " · " : "") + timeLabel(position) }
    if count > 1 { return AppLanguage.text("Episodes") + " · " + String(count) }
    if item.isEpisode { return episodeLabel }
    return duration > 0 ? timeLabel(duration) : origin
  }

  private func play() {
    store.openMedia(item, opening: VideoCover.opening(cover, revision: store.coverRevision, position: coverPosition))
  }

  private func open() {
    if item.isEpisode { episodes() } else { play() }
  }

  var body: some View {
    Group {
      if style == .featured {
        HStack(spacing: 0) {
          VStack(alignment: .leading, spacing: 3) {
            Text(item.displayTitle).font(.title.bold())
              .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            if item.isEpisode || item.n("tracks") > 0 {
              HStack(spacing: 6) {
                if item.isEpisode { Text(episodeLabel) }
                if item.n("tracks") > 0 { Image(systemName: "captions.bubble.fill").accessibilityLabel("Subtitles") }
              }.font(.subheadline).foregroundStyle(.secondary)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityAddTraits(.isHeader)
          Button(action: toggleFavorite) {
            Image(systemName: starred ? "star.fill" : "star")
              .foregroundStyle(starred ? Color.orange : Color.primary)
              .frame(width: 44, height: 44).contentShape(Rectangle())
          }.accessibilityLabel(favoriteTitle)
          options
        }.font(.title3)
      } else if style == .shelf {
        shelfCard
      } else {
        card
      }
    }
    .coverPicker($pickingCover)
    .opacity(store.openingCover?.source === coverPosition ? 0 : 1)
    .renameDisplay($rename, store: store)
    .contextMenu {
      if item.isEpisode {
        Button(action: episodes) { Label("Episodes", systemImage: "list.bullet") }
        Button(favoriteTitle, action: toggleFavorite)
      } else { actions }
    }
  }

  private var shelfCard: some View {
    VStack(spacing: 0) {
      Button(action: open) {
        VideoCover(item: cover, expanded: true, aspectRatio: 1.6)
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { coverPosition.frame = $0 }
          .overlay { if item.isEpisode { SeriesArtwork(id: item.collectionID) } }
          .overlay(alignment: .bottomTrailing) {
            if item.isEpisode {
              Label(String(count), systemImage: "rectangle.stack.fill")
                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 7).padding(.vertical, 4)
                .background(.black.opacity(0.7), in: Capsule()).padding(7)
            }
          }
      }
      .buttonStyle(.plain)
      .accessibilityLabel(item.isEpisode ? item.displayTitle + ", " + badge : item.displayTitle)
      .accessibilityHint(item.isEpisode ? "Episodes" : "Play")
      .accessibilityIdentifier("library.shelfCover")
      HStack(spacing: 0) {
        Button(action: open) {
          Text(item.displayTitle).font(.subheadline.weight(.semibold))
            .lineLimit(typeSize.isAccessibilitySize ? nil : 2).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
        if !item.isEpisode { menu.tint(.secondary) }
      }
    }
  }

  private var card: some View {
    VStack(spacing: 0) {
      Button {
        if resume { play() } else { open() }
      } label: {
        VideoCover(item: cover, expanded: true)
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { coverPosition.frame = $0 }
          .overlay { if item.isEpisode { SeriesArtwork(id: item.collectionID) } }
          .overlay(alignment: .bottomLeading) {
            HStack(spacing: 4) {
              if resume { Image(systemName: "play.fill") }
              if item.n("tracks") > 0 { Image(systemName: "captions.bubble.fill") }
              Text(badge).monospacedDigit().lineLimit(1)
            }
            .font(.caption.weight(.medium)).foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(.black.opacity(0.64), in: RoundedRectangle(cornerRadius: 6)).padding(8)
          }
          .overlay(alignment: .bottom) {
            if canResume && duration > 0 {
              ProgressView(value: Double(position) / Double(duration))
                .background(.black.opacity(0.35)).clipShape(Capsule()).padding(.horizontal, 8)
            }
          }
      }
      .buttonStyle(.plain)
      .accessibilityLabel(item.displayTitle + ", " + badge)
      .overlay(alignment: .topTrailing) {
        Button(action: toggleFavorite) {
          Image(systemName: starred ? "star.fill" : "star")
            .font(.subheadline.weight(.semibold)).foregroundStyle(starred ? Color.yellow : .white)
            .frame(width: 32, height: 32).background(.black.opacity(0.54), in: Circle())
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(favoriteTitle)
      }
      HStack(spacing: 0) {
        Button(action: open) {
          Text(item.displayTitle).font(.subheadline.weight(.semibold))
            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
        options
      }
    }
  }

  @ViewBuilder private var options: some View {
    if item.isEpisode {
      Button(action: open) {
        Label("Episodes", systemImage: "list.bullet").labelStyle(.iconOnly).frame(width: 44, height: 44)
      }
    } else { menu }
  }

  private var menu: some View {
    Menu { actions } label: {
      Label("Video options", systemImage: "ellipsis")
        .labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(Rectangle())
    }.buttonStyle(.borderless).accessibilityIdentifier("library.videoOptions")
  }

  private func toggleFavorite() {
    store.change("favorite", ["id":item.identifier])
  }

  @ViewBuilder private var actions: some View {
    Button { rename = DisplayNameEdit(item) } label: { Label("Rename", systemImage: "pencil") }
    CoverActions(id: item.identifier, picking: $pickingCover)
    Button(action: add) { Label("Add to series", systemImage: "rectangle.stack.badge.plus") }
      .accessibilityIdentifier("library.addToSeries")
    Button(action: toggleFavorite) {
      Label(favoriteTitle, systemImage: starred ? "star.slash" : "star")
    }
    Button(action: move) { Label("Move to folder", systemImage: "folder") }
    Divider()
    Button(role: .destructive, action: remove) { Label("Remove", systemImage: "trash") }
  }
}

struct EmptySeriesCard: View {
  let show: Record
  var aspectRatio: CGFloat = 16 / 9
  let open: () -> Void
  @EnvironmentObject private var store: LibraryStore

  var body: some View {
    let favorite = show.n("favorite") == 1
    VStack(spacing: 0) {
      Button(action: open) {
        RoundedRectangle(cornerRadius: 14)
          .fill(Color.accentColor.opacity(0.1))
          .aspectRatio(aspectRatio, contentMode: .fit)
          .overlay {
            VStack(spacing: 6) {
              Image(systemName: "rectangle.stack.badge.plus").font(.title2)
              Text("No episodes yet").font(.caption)
            }.foregroundStyle(.tint)
          }
          .overlay { SeriesArtwork(id: show.identifier) }
      }
      .accessibilityLabel(show.s("title"))
      .overlay(alignment: .topTrailing) {
        Button { store.change("seriesFavorite", ["id": show.identifier]) } label: {
          Image(systemName: favorite ? "star.fill" : "star")
            .foregroundStyle(favorite ? Color.orange : Color.secondary)
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(favorite ? AppLanguage.text("Remove series from favorites")
                                     : AppLanguage.text("Add series to favorites"))
      }
      Button(action: open) {
        HStack {
          Text(show.s("title")).font(.subheadline.weight(.semibold)).lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "list.bullet").foregroundStyle(.tint)
        }.frame(minHeight: 44).contentShape(Rectangle())
      }
    }.buttonStyle(.plain)
  }
}
