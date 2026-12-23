import SwiftUI

struct PlaybackActions: View {
  @EnvironmentObject private var store: LibraryStore
  let media: Record
  let live: Bool

  var body: some View {
    let current = store.media.first { $0.identifier == media.identifier } ?? media
    let favorite = current.n("favorite") == 1
    let label = media.isEpisode
      ? (favorite ? AppLanguage.text("Remove series from favorites") : AppLanguage.text("Add series to favorites"))
      : (favorite ? AppLanguage.text("Remove from favorites") : AppLanguage.text("Add to favorites"))
    Button { store.change("favorite", ["id": media.identifier]) } label: {
      Label(label, systemImage: favorite ? "star.fill" : "star").labelStyle(.iconOnly)
        .frame(minWidth: 38, minHeight: 44).contentShape(Rectangle())
    }
    .accessibilityIdentifier("player.favorite")
    if !live, current.s("kind") == "online_stream",
       let url = try? PlaybackDownload.mediaURL(media.s("url")), PlaybackDownload.supports(url) {
      if let active = store.saving, active.source == url || active.mediaID == media.identifier {
        PlaybackTransferProgress(active: active)
      } else {
        let resume = store.state.list("tasks").contains { $0.s("url") == url.absoluteString }
        Button {
          store.downloadVideo(url, title: media.s("title"), position: store.playbackMs)
        } label: {
          Label(resume ? AppLanguage.text("Resume") : AppLanguage.text("Download"),
                systemImage: resume ? "arrow.down.circle.fill" : "arrow.down.circle")
            .labelStyle(.iconOnly).frame(minWidth: 38, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("player.download")
      }
    }
  }
}

private struct PlaybackTransferProgress: View {
  @ObservedObject var active: PlaybackDownload
  var percent: Int { active.percent }
  var body: some View {
    if !active.completed {
      ProgressView(value: percent == 0 ? nil : Double(percent), total: 100)
        .progressViewStyle(.circular).frame(width: 38, height: 44)
        .accessibilityLabel(active.queued ? AppLanguage.text("Queued") : AppLanguage.text("Downloads"))
    }
  }
}

struct PlaybackEpisodes: View {
  @State private var choosing = false
  @EnvironmentObject private var store: LibraryStore
  let media: Record

  private func label(_ item: Record) -> String {
    String(format: AppLanguage.text("Episode %d"), item.n("episode"))
  }

  var body: some View {
    if media.isEpisode {
      let episodes = EpisodeQueue.ordered(store.media, for: media)
      if episodes.count > 1, let index = episodes.firstIndex(where: { $0.identifier == media.identifier }) {
        HStack(spacing: 12) {
          Button {
            if index > 0 { store.openMedia(episodes[index - 1]) }
          } label: {
            Label("Previous episode", systemImage: "backward.end.fill").labelStyle(.iconOnly)
              .frame(width: 44, height: 44).contentShape(Rectangle())
          }.disabled(index == 0).accessibilityIdentifier("player.previous")
          Button { choosing = true } label: {
            HStack(spacing: 6) {
              Text(label(media)).font(.subheadline.weight(.medium))
              Image(systemName: "square.grid.2x2").font(.caption.weight(.medium))
            }.frame(minHeight: 44)
          }
          .accessibilityIdentifier("player.episodes")
          .accessibilityHint("Episodes")
          .popover(isPresented: $choosing, arrowEdge: .top) {
            EpisodeGrid(episodes: episodes, current: index) { item in
              choosing = false
              if item.identifier != media.identifier { store.openMedia(item) }
            }
            .presentationCompactAdaptation(.popover)
          }
          Button {
            if index + 1 < episodes.count { store.openMedia(episodes[index + 1]) }
          } label: {
            Label("Next episode", systemImage: "forward.end.fill").labelStyle(.iconOnly)
              .frame(width: 44, height: 44).contentShape(Rectangle())
          }.disabled(index == episodes.count - 1).accessibilityIdentifier("player.next")
        }
        .frame(maxWidth: .infinity)
      }
    }
  }
}

// Bound the popover by the number of real episodes, even when numbering has gaps.
private struct EpisodeGrid: View {
  private static let pageSize = 20
  let episodes: [Record]
  let current: Int
  let choose: (Record) -> Void
  @State private var page: Int

  init(episodes: [Record], current: Int, choose: @escaping (Record) -> Void) {
    self.episodes = episodes
    self.current = current
    self.choose = choose
    _page = State(initialValue: current / Self.pageSize)
  }

  private var pageCount: Int { (episodes.count + Self.pageSize - 1) / Self.pageSize }
  private var columns: Int { min(5, episodes.count) }
  private var width: CGFloat { CGFloat(columns * 52 - 6) }

  var body: some View {
    let start = min(page, pageCount - 1) * Self.pageSize
    let count = min(Self.pageSize, episodes.count - start)
    VStack(alignment: .leading, spacing: 6) {
      if pageCount > 1 {
        ScrollViewReader { reader in
          ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 6) {
              ForEach(0..<pageCount, id: \.self) { i in
                let first = episodes[i * Self.pageSize].n("episode")
                let last = episodes[min((i + 1) * Self.pageSize, episodes.count) - 1].n("episode")
                Button { page = i } label: {
                  Text(first == last ? String(first) : "\(first)–\(last)")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(i == page ? Color.accentColor : .secondary)
                    .padding(.horizontal, 6).frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }.accessibilityAddTraits(i == page ? .isSelected : []).id(i)
              }
            }
          }
          .frame(width: width, height: 44)
          .onAppear { reader.scrollTo(page, anchor: .center) }
        }
      }
      ForEach(0..<((count + columns - 1) / columns), id: \.self) { row in
        HStack(spacing: 6) {
          ForEach(0..<min(columns, count - row * columns), id: \.self) { col in
            cell(start + row * columns + col)
          }
        }
      }
    }
    .frame(width: width, alignment: .leading)
    .padding(12)
    .buttonStyle(.plain)
    .fixedSize()
  }

  private func cell(_ index: Int) -> some View {
    let number = episodes[index].n("episode")
    let selected = current == index
    return Button { choose(episodes[index]) } label: {
      Text(String(number)).font(.body.weight(.semibold)).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.6)
        .foregroundStyle(selected ? Color.white : Color.primary)
        .frame(width: 46, height: 44)
        .background(selected ? Color.accentColor : Color(uiColor: .tertiarySystemFill),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    .accessibilityLabel(String(format: AppLanguage.text("Episode %d"), number))
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("player.episode.\(number)")
  }
}
