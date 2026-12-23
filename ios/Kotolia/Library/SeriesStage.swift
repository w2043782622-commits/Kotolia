import SwiftUI

/// The series opens like a film: its cover, its name and the episode to watch next.
struct SeriesStage: View {
  let title: String
  let id: String
  let items: [Record]
  let coverID: String
  let tone: Ambient
  let size: CGSize
  let edges: EdgeInsets
  let facing: Bool
  let play: (Record) -> Void

  /// Continue the latest unfinished episode, then the one after the last finished episode.
  private var next: Record? {
    let recent = items.filter { $0.n("playedOrder") > 0 }.max { $0.n("playedOrder") < $1.n("playedOrder") }
    guard let recent else { return items.first }
    if recent.n("duration") > 0 && recent.n("position") >= recent.n("duration") {
      return EpisodeQueue.next(after: recent, in: items) ?? items.first
    }
    return recent
  }

  var body: some View {
    let cover = items.first { $0.identifier == coverID } ?? items.first
    ZStack(alignment: .bottomLeading) {
      Group {
        if let cover { VideoCover(item: cover, expanded: true, featured: true) } else { TitleCover(title: title) }
      }
      .overlay { SeriesArtwork(id: id, featured: true) }
      .frame(width: size.width, height: size.height)
      LinearGradient(stops: [
        .init(color: tone.shade.opacity(0.58), location: 0), .init(color: tone.shade.opacity(0), location: 0.3),
        .init(color: tone.shade.opacity(0.7), location: 0.68), .init(color: tone.shade, location: 0.94),
      ], startPoint: .top, endPoint: .bottom)
      VStack(alignment: .leading, spacing: 10) {
        Text(title).font(.system(size: 34, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.7)
          .accessibilityAddTraits(.isHeader)
        if !items.isEmpty { Text(episodeCount(items.count)).font(.subheadline).foregroundStyle(.white.opacity(0.82)) }
        if let next {
          Button { play(next) } label: {
            HStack(spacing: 8) {
              Image(systemName: "play.fill")
              Text(next.watched > 0 && next.watched < 1 ? "stage_resume" : "Play")
              Text(String(format: AppLanguage.text("Episode %d"), max(1, next.n("episode"))))
            }.font(.headline).foregroundStyle(Palette.night).padding(.horizontal, 24).frame(minHeight: 50)
              .background(.white, in: Capsule())
          }.buttonStyle(PressStyle(scale: 0.94)).accessibilityIdentifier("series.resume")
        }
      }.foregroundStyle(.white).padding(.horizontal, 20).padding(.bottom, edges.bottom + (facing ? 0 : 38)).frame(maxWidth: 660, alignment: .leading)
        .padding(.leading, edges.leading).padding(.trailing, edges.trailing)
    }
    .frame(width: size.width, height: size.height).clipped()
    .modifier(RisingPage(tone: tone, shown: !facing))
  }
}
