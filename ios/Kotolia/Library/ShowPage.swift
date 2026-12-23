import SwiftUI

/// A show on a media server. Each season brings its own picture, and the page takes its colour.
struct ShowPage: View {
  @ObservedObject var show: RemoteShow
  @EnvironmentObject private var store: LibraryStore

  private func play(_ item: Record, _ local: Record?) {
    show.remember()
    if let local { store.openMedia(local) }
    else { store.openRemote(item.namedEpisode(show.row.s("Title")), poster: PosterCache.saved(show.server, item.s("Poster"))) }
  }

  var body: some View {
    let season = show.season
    let episodes = season?.episodes ?? []
    let films = Dictionary(store.media.filter { $0.serverID == show.server.id }.map { ($0.s("url"), $0) }) { first, _ in first }
    let watched = episodes.map { watchedPart($0, films[$0.s("Source")]) }
    let next = nextEpisode(watched)
    let parts = episodeParts(episodes.count)
    let part = season?.part.flatMap { parts.contains($0) ? $0 : nil } ?? parts.first { $0.contains(next ?? 0) } ?? parts[0]
    PicturePage(title: show.row.s("Title"), subtitle: (show.seasons?.count ?? 0) > 1 ? season?.row.s("Title") ?? "" : "",
                picture: scene(season), share: 0.58) {
      ShowTitle(show: show, next: next.map { (episodes[$0], watched[$0]) }) { play($0, films[$0.s("Source")]) }
    } content: {
      VStack(alignment: .leading, spacing: 14) {
        if let seasons = show.seasons, seasons.count > 1 { Seasons(show: show, seasons: seasons) }
        if parts.count > 1 { EpisodeParts(episodes: episodes, watched: watched, parts: parts, shown: part) { show.show($0) } }
        LazyVStack(spacing: 0) {
          ForEach(Array(part), id: \.self) { index in
            let item = episodes[index]
            Button { play(item, films[item.s("Source")]) } label: {
              EpisodeRow(server: show.server, item: item, watched: watched[index], next: index == next)
            }.buttonStyle(PressStyle(scale: 0.98)).accessibilityIdentifier("show.episode")
          }
        }.id(String(show.chosen) + "-" + String(part.lowerBound)).transition(.opacity)
        status(season)
      }.animation(.easeInOut(duration: 0.24), value: part).frame(maxWidth: 820).frame(maxWidth: .infinity)
    } actions: { EmptyView() }
    .task(id: show.chosen) { await show.load() }
  }

  /// A season without a wide picture keeps the show's own.
  private func scene(_ season: RemoteSeason?) -> Record {
    var scene = RemoteTitle.standIn(show.server, show.row, wide: true)
    if let picture = season?.row.s("Backdrop"), !picture.isEmpty { scene["poster"] = picture }
    return scene
  }

  @ViewBuilder private func status(_ season: RemoteSeason?) -> some View {
    let error = show.error.isEmpty ? season?.error ?? "" : show.error
    Group {
      if !error.isEmpty {
        VStack {
          Text(error).foregroundStyle(.secondary).multilineTextAlignment(.center)
          Button("Try again") { Task { await show.load() } }.frame(minHeight: 44)
        }
      } else if show.seasons == nil || (season != nil && season?.episodes == nil) { ProgressView() }
      else if season?.episodes?.isEmpty != false { Text("No videos in this folder").foregroundStyle(.secondary) }
    }.frame(maxWidth: .infinity).padding(.horizontal, 20)
  }
}

private struct ShowTitle: View {
  @ObservedObject var show: RemoteShow
  let next: (item: Record, watched: Double)?
  let play: (Record) -> Void
  @State private var open = false

  var body: some View {
    let count = show.season?.episodes?.count ?? 0
    let seasons = show.seasons?.count ?? 0
    let words = show.season?.row.s("Overview") ?? ""
    VStack(alignment: .leading, spacing: 11) {
      Text(show.row.s("Title")).font(.system(size: 42, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
      HStack(spacing: 14) {
        if show.row.n("Year") > 0 { Text(verbatim: String(show.row.n("Year"))) }
        if seasons > 1 { Text(String(format: AppLanguage.text("%d seasons"), seasons)) }
        if count > 0 { Text(episodeCount(count)) }
        Text(show.server.name).lineLimit(1)
      }.font(.subheadline.monospacedDigit()).foregroundStyle(.white.opacity(0.82))
      let overview = words.isEmpty ? show.row.s("Overview") : words
      if !overview.isEmpty {
        Text(overview).font(.subheadline).foregroundStyle(.white.opacity(0.88)).lineLimit(open ? 9 : 2)
          .onTapGesture { withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { open.toggle() } }
      }
      if let next {
        Button { play(next.item) } label: {
          HStack(spacing: 8) {
            Image(systemName: "play.fill")
            Text(next.watched >= 0.01 && next.watched < 0.95 ? "stage_resume" : "Play")
            if next.item.n("Episode") > 0 { Text(String(format: AppLanguage.text("Episode %d"), next.item.n("Episode"))) }
          }.font(.headline).foregroundStyle(Palette.night).padding(.horizontal, 24).frame(minHeight: 50).background(.white, in: Capsule())
        }.buttonStyle(PressStyle(scale: 0.94)).accessibilityIdentifier("show.play")
      }
    }.padding(.horizontal, 20).frame(maxWidth: 680, alignment: .leading)
  }
}

/// The season being watched stands taller than its neighbours.
private struct Seasons: View {
  @ObservedObject var show: RemoteShow
  let seasons: [RemoteSeason]

  var body: some View {
    ScrollViewReader { reader in
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(alignment: .top, spacing: 12) {
          ForEach(Array(seasons.enumerated()), id: \.offset) { index, season in
            let active = index == show.chosen
            let number = season.row.n("Season")
            Button { withAnimation(.spring(response: 0.38, dampingFraction: 0.76)) { show.chosen = index } } label: {
              VStack(alignment: .leading, spacing: 7) {
                Color.clear.aspectRatio(2 / 3, contentMode: .fit).overlay { ServerCover(server: show.server, item: season.row, plain: true) }
                  .overlay(.black.opacity(active ? 0 : 0.3)).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(number > 0 ? String(format: AppLanguage.text("Season %d"), number) : season.row.s("Title"))
                  .font(.footnote.weight(active ? .bold : .regular)).lineLimit(1).opacity(active ? 1 : 0.66)
              }.frame(width: active ? 104 : 82)
            }.buttonStyle(PressStyle()).accessibilityElement(children: .combine).accessibilityAddTraits(active ? .isSelected : []).id(index)
          }
        }.padding(.horizontal, 20)
      }
      .onAppear { reader.scrollTo(show.chosen, anchor: .center) }
      .onChange(of: show.chosen) { value in withAnimation { reader.scrollTo(value, anchor: .center) } }
    }.frame(minHeight: 184, alignment: .top).modifier(ClearOfBars())
  }
}

/// A long season is shown part by part. Parts that have been watched to the end step back.
private struct EpisodeParts: View {
  let episodes: [Record]
  let watched: [Double]
  let parts: [Range<Int>]
  let shown: Range<Int>
  let choose: (Range<Int>) -> Void

  private func number(_ index: Int) -> Int { episodes[index].n("Episode") > 0 ? episodes[index].n("Episode") : index + 1 }

  var body: some View {
    ScrollViewReader { reader in
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(parts, id: \.lowerBound) { part in
            let active = part == shown
            let done = part.allSatisfy { watched[$0] >= 0.95 }
            Button { choose(part) } label: {
              HStack(spacing: 5) {
                if done { Image(systemName: "checkmark").imageScale(.small).accessibilityLabel("Watched") }
                Text(verbatim: "\(number(part.lowerBound))–\(number(part.upperBound - 1))").monospacedDigit()
              }.font(.subheadline.weight(.semibold)).foregroundStyle(active ? Palette.background : Palette.ink.opacity(done ? 0.5 : 0.9))
                .padding(.horizontal, 18).frame(minHeight: 44).background(active ? Palette.ink : Palette.chip, in: Capsule())
            }.buttonStyle(PressStyle(scale: 0.94)).accessibilityAddTraits(active ? .isSelected : []).id(part.lowerBound)
          }
        }.padding(.horizontal, 20)
      }
      .onAppear { reader.scrollTo(shown.lowerBound, anchor: .center) }
      .onChange(of: shown) { value in withAnimation { reader.scrollTo(value.lowerBound, anchor: .center) } }
    }.modifier(ClearOfBars())
  }
}

private struct EpisodeRow: View {
  let server: MediaServer
  let item: Record
  let watched: Double
  let next: Bool

  var body: some View {
    HStack(alignment: .top, spacing: 14) {
      Color.clear.frame(width: 150, height: 84).overlay { ServerCover(server: server, item: item, plain: true) }
        .overlay(alignment: .bottom) { if watched > 0 && watched < 0.95 { WatchedBar(amount: watched).padding(7) } }
        .overlay(alignment: .topTrailing) {
          if watched >= 0.95 {
            Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(.white).frame(width: 22, height: 22)
              .background(.black.opacity(0.55), in: Circle()).padding(7).accessibilityLabel("Watched")
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
      VStack(alignment: .leading, spacing: 3) {
        Text(item.s("Title")).font(.subheadline.weight(next ? .bold : .semibold)).lineLimit(2)
        HStack(spacing: 10) {
          if item.n("Episode") > 0 {
            Text(String(format: AppLanguage.text("Episode %d"), item.n("Episode"))).foregroundStyle(next ? Palette.accent : .secondary)
          }
          if item.n("Duration") > 0 { Text(timeLabel(item.n("Duration"))).foregroundStyle(.secondary) }
        }.font(.caption.monospacedDigit())
        if !item.s("Overview").isEmpty { Text(item.s("Overview")).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
      }.multilineTextAlignment(.leading)
      Spacer(minLength: 0)
    }.padding(.horizontal, 20).padding(.vertical, 9).contentShape(Rectangle()).accessibilityElement(children: .combine)
  }
}
