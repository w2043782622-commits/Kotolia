import SwiftUI

/// What a scope chip or a card can ask the library to do.
struct LibraryActions {
  var choose: (String) -> Void
  var connect: () -> Void
  var episodes: (String) -> Void
  var add: (Record) -> Void
  var move: (Record) -> Void
  var remove: (Record) -> Void
  var inspect: (MediaServer, Record) -> Void
  /// All libraries of one server.
  var index: (String) -> Void
  /// A title on the stage that lives on a server. Playing starts it, otherwise it is described first.
  var remote: (String, Record, _ play: Bool) -> Void
}

/// One film fills the screen. Its colours, title and controls belong to the same picture.
struct Stage: View {
  let contents: LibraryContents
  @Binding var selection: String?
  let tone: Ambient
  let size: CGSize
  /// What the camera, a bar or a fold takes. The picture runs beneath it, the words stay clear.
  let edges: EdgeInsets
  /// The shelf lies beside the picture instead of below it.
  let facing: Bool
  let actions: LibraryActions
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.accessibilityReduceMotion) private var still
  @State private var positions = [String: CoverPosition]()

  private var short: Bool { size.height < 400 }

  private func play(_ video: Record) {
    if let title = video.remoteTitle { return actions.remote(video.serverID ?? "", title, true) }
    var target = video
    if video.n("duration") > 0 && video.n("position") >= video.n("duration") { target["position"] = 0 }
    let opening = positions[video.collectionID].flatMap {
      VideoCover.opening(contents.cover(for: video), revision: store.coverRevision, position: $0, featured: true)
    }
    store.openMedia(target, opening: opening)
  }

  var body: some View {
    let items = contents.featured
    if let video = items.first(where: { $0.collectionID == selection }) ?? items.first {
      ZStack(alignment: .bottomLeading) {
        TabView(selection: Binding(get: { video.collectionID }, set: { selection = $0 })) {
          ForEach(items, id: \.collectionID) { item in
            picture(item).tag(item.collectionID)
          }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(width: size.width, height: size.height)
        LinearGradient(stops: [
          .init(color: tone.shade.opacity(0.62), location: 0), .init(color: tone.shade.opacity(0), location: 0.24),
          .init(color: tone.shade.opacity(0), location: 0.34), .init(color: tone.shade.opacity(0.72), location: 0.66),
          .init(color: tone.shade, location: 0.9),
        ], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
        VStack(alignment: .leading, spacing: short ? 10 : 16) {
          StageTitle(video: video, short: short, play: { play(video) }, actions: actions)
            .id(video.identifier).transition(.opacity)
          if items.count > 1 && !short {
            Filmstrip(contents: contents, current: video.collectionID) { id in
              withAnimation(still ? nil : .spring(response: 0.45, dampingFraction: 0.86)) { selection = id }
            }
          }
        }
        .padding(.bottom, edges.bottom + (facing ? 0 : short ? 32 : 40)).padding(.leading, edges.leading).padding(.trailing, edges.trailing)
      }
      .animation(.easeInOut(duration: 0.3), value: video.identifier)
      .frame(width: size.width, height: size.height).clipped()
      .modifier(RisingPage(tone: tone, shown: !facing))
      .onAppear { track(items) }
      .onChange(of: items.map(\.collectionID)) { _ in track(items) }
    }
  }

  private func track(_ items: [Record]) {
    for item in items where positions[item.collectionID] == nil { positions[item.collectionID] = CoverPosition() }
  }

  private func picture(_ item: Record) -> some View {
    let position = positions[item.collectionID]
    return Button { play(item) } label: {
      GeometryReader { page in
        let frame = page.frame(in: .global)
        // The picture lags behind its frame, as if seen through a window.
        VideoCover(item: contents.cover(for: item), expanded: true, featured: true)
          .overlay { if item.isEpisode { SeriesArtwork(id: item.collectionID, featured: true) } }
          .frame(width: size.width, height: size.height)
          .offset(x: still ? 0 : -frame.minX * 0.32, y: still ? 0 : max(0, -frame.minY) * 0.38)
      }
      .frame(width: size.width, height: size.height).clipped().contentShape(Rectangle())
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { position?.frame = $0 }
    }
    .buttonStyle(.plain).ignoresSafeArea().background(EdgeToEdgePager())
    .opacity(position != nil && store.openingCover?.source === position ? 0 : 1)
    .accessibilityLabel(item.displayTitle).accessibilityHint("Play")
    .accessibilityIdentifier("library.featuredCover")
  }
}

/// The pager insets itself for the camera beside it once more and rests half that far from its pages.
private struct EdgeToEdgePager: UIViewRepresentable {
  func makeUIView(context: Context) -> Probe { Probe() }
  func updateUIView(_ view: Probe, context: Context) {}

  final class Probe: UIView {
    override func didMoveToWindow() {
      super.didMoveToWindow()
      var above = superview
      while let view = above {
        // The pager would also frost the picture under the bar.
        if #available(iOS 26, *), let scroll = view as? UIScrollView { scroll.topEdgeEffect.isHidden = true }
        if let scroll = view as? UIScrollView, scroll.contentInsetAdjustmentBehavior != .never {
          scroll.contentInsetAdjustmentBehavior = .never
          let width = max(1, scroll.bounds.width)
          scroll.contentOffset.x = max(0, (scroll.contentOffset.x / width).rounded() * width)
        }
        if view is UICollectionView { return }
        above = view.superview
      }
    }
  }
}

private struct StageTitle: View {
  let video: Record
  let short: Bool
  let play: () -> Void
  let actions: LibraryActions
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dynamicTypeSize) private var typeSize
  @AppStorage(.target) private var target: String
  @State private var line: (translation: String, text: String)?
  @State private var pickingCover: String?
  @State private var rename: DisplayNameEdit?

  private var resumes: Bool { video.watched > 0 && video.watched < 1 }

  var body: some View {
    let starred = video.n("favorite") == 1
    let title = video.remoteTitle
    VStack(alignment: .leading, spacing: short ? 8 : 12) {
      Group {
        if let line, !short, !typeSize.isAccessibilitySize { lastLine(line.translation, line.text) }
        Text(video.displayTitle).font(.system(size: short ? 28 : 38, weight: .heavy)).minimumScaleFactor(0.7)
          .lineLimit(short ? 1 : 2).accessibilityAddTraits(.isHeader)
        HStack(spacing: 14) {
          if video.isEpisode { Text(String(format: AppLanguage.text("Episode %d"), max(1, video.n("episode")))) }
          if resumes {
            Text(String(format: AppLanguage.text("%@ left"), timeLabel(video.n("duration") - video.n("position"))))
          } else if video.n("duration") > 0 { Text(timeLabel(video.n("duration"))) }
          else if let title, !title.titleDetail.isEmpty { Text(title.titleDetail) }
          SourceLabel(video: video)
        }.font(.subheadline.monospacedDigit()).foregroundStyle(.white.opacity(0.82)).lineLimit(1)
      }.allowsHitTesting(false)
      HStack(spacing: 10) {
        let show = title?.isFolder == true
        Button(action: play) {
          Label(show ? "Episodes" : resumes ? "stage_resume" : "Play", systemImage: show ? "list.bullet" : "play.fill").font(.headline)
            .foregroundStyle(Palette.night).padding(.horizontal, 24).frame(minHeight: 50)
            .background(.white, in: Capsule())
        }.accessibilityIdentifier("library.resume")
        if let title {
          // Plain files have nothing more to say about themselves.
          if !show, RemoteShelves.server(of: video)?.isCatalog == true {
            Button { actions.remote(video.serverID ?? "", title, false) } label: { circle("info") }.accessibilityLabel("About this film")
          }
        } else {
        Button { store.change(.toggleFavorite(video.identifier)) } label: {
          circle(starred ? "star.fill" : "star")
        }.accessibilityLabel(starred ? "Remove from favorites" : "Add to favorites")
        if video.isEpisode {
          Button { actions.episodes(video.collectionID) } label: { circle("list.bullet") }.accessibilityLabel("Episodes")
        } else {
          Menu { VideoActions(item: video, actions: actions, picking: $pickingCover, rename: $rename) } label: {
            circle("ellipsis")
          }.accessibilityLabel("Video options").accessibilityIdentifier("library.videoOptions")
        }
        }
      }.buttonStyle(PressStyle(scale: 0.94))
    }
    .foregroundStyle(.white).shadow(color: .black.opacity(0.18), radius: 8, y: 2)
    .padding(.horizontal, 20).frame(maxWidth: 660, alignment: .leading)
    .coverPicker($pickingCover).renameDisplay($rename, store: store)
    .task(id: video.identifier + String(video.n("position")) + target) { await readLastLine() }
  }

  private func circle(_ icon: String) -> some View {
    Image(systemName: icon).font(.headline).foregroundStyle(.white).frame(width: 50, height: 50)
      .background(.white.opacity(0.18), in: Circle()).contentShape(Circle())
  }

  private func lastLine(_ translation: String, _ text: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(translation.isEmpty ? text : translation).font(.headline).lineLimit(2)
      if !translation.isEmpty && !text.isEmpty { Text(text).font(.footnote).foregroundStyle(.white.opacity(0.76)).lineLimit(1) }
    }.padding(.horizontal, 11).padding(.vertical, 7)
      .background(.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
  }

  /// The line that was on screen when playback stopped, in both languages.
  private func readLastLine() async {
    line = nil
    guard MediaRecord(row: video).hasSubtitleVersions, video.n("position") > 0,
          let view = try? await Core.call(.studio(video.identifier, target: target)), !Task.isCancelled else { return }
    let time = video.n("position") - view.n("offset")
    guard let row = view.list("rows").last(where: { $0.n("start") <= time }),
          !row.s("translation").isEmpty || !row.s("text").isEmpty else { return }
    withAnimation(.easeOut(duration: 0.25)) { line = (row.s("translation"), row.s("text")) }
  }
}

/// Frames of what is up next replace page dots and show how far each film has been watched.
private struct Filmstrip: View {
  let contents: LibraryContents
  let current: String
  let select: (String) -> Void

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 7) {
        ForEach(contents.featured, id: \.collectionID) { item in
          let active = item.collectionID == current
          Button { select(item.collectionID) } label: {
            VideoCover(item: contents.cover(for: item), fills: true)
              .frame(width: active ? 88 : 52, height: 42)
              .overlay { if !active { Color.black.opacity(0.34) } }
              .overlay(alignment: .bottom) {
                if item.watched > 0 { WatchedBar(amount: item.watched, height: 3).padding(5) }
              }
              .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
          }
          .buttonStyle(PressStyle(scale: 0.92)).accessibilityLabel(item.displayTitle)
          .accessibilityAddTraits(active ? .isSelected : [])
        }
      }.padding(.horizontal, 20)
    }
  }
}

/// Where a film lives. Local files and servers share the shelf, so each one says where it comes from.
struct SourceLabel: View {
  @EnvironmentObject private var remote: RemoteShelves
  let video: Record
  var body: some View {
    let (icon, name) = source
    HStack(spacing: 4) {
      Image(systemName: icon).imageScale(.small).accessibilityHidden(true)
      Text(name).lineLimit(1)
    }
  }
  private var source: (String, String) {
    if video.s("kind") == "downloaded" { return ("arrow.down.circle", AppLanguage.text("Downloaded")) }
    if let id = video.serverID { return (remote.named(id)?.symbol ?? "server.rack", remote.named(id)?.name ?? AppLanguage.text("Server")) }
    if video.s("kind") == "online_stream" { return ("globe", AppLanguage.text("Online")) }
    return ("iphone", AppLanguage.text("source_device"))
  }
}
