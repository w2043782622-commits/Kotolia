import SwiftUI

/// The front of the folder: a tab on the left that eases down to a straight lip.
private struct Pocket: Shape {
  static let tab = 0.5
  func path(in rect: CGRect) -> Path {
    let (wide, high) = (rect.width, rect.height)
    let tab = high * Self.tab, lip = high * 0.6, bend = wide * 0.1, round = high * 0.08, turn = wide * 0.36
    var path = Path()
    path.move(to: CGPoint(x: 0, y: tab + round))
    path.addQuadCurve(to: CGPoint(x: round, y: tab), control: CGPoint(x: 0, y: tab))
    path.addLine(to: CGPoint(x: turn, y: tab))
    path.addCurve(to: CGPoint(x: turn + bend, y: lip), control1: CGPoint(x: turn + bend * 0.6, y: tab),
                  control2: CGPoint(x: turn + bend * 0.4, y: lip))
    path.addLine(to: CGPoint(x: wide - round, y: lip))
    path.addQuadCurve(to: CGPoint(x: wide, y: lip + round), control: CGPoint(x: wide, y: lip))
    path.addLine(to: CGPoint(x: wide, y: high))
    path.addLine(to: CGPoint(x: 0, y: high))
    path.closeSubpath()
    return path
  }
}

/// A folder shows what is in it: up to three of its films stand in a pocket and rise when it is touched.
/// The contents are read once per visit, so opening the folder afterwards needs no waiting.
struct FolderCover: View {
  @ObservedObject var folders: RemoteFolders
  let item: Record
  @Environment(\.pressed) private var pressed
  @Environment(\.accessibilityReduceMotion) private var still

  var body: some View {
    let page = folders.peeks[item.s("ID")]
    let rows = page?.list("items") ?? []
    let films = rows.filter { !$0.isFolder }
    let cards = Array((films + rows.filter(\.isFolder)).prefix(3))
    let inks = Palette.inks(for: item.s("Title"))
    GeometryReader { cover in
      let (wide, high) = (cover.size.width, cover.size.height)
      let lift = pressed && !still ? 1.0 : 0
      let fan = cards.isEmpty ? 0.0 : 1
      ZStack(alignment: .top) {
        LinearGradient(colors: inks, startPoint: .topLeading, endPoint: .bottomTrailing).overlay(.black.opacity(0.34))
        // The middle card stands in front, so it is drawn last.
        ForEach([1, 2, 0].filter { $0 < cards.count }, id: \.self) { slot in
          let side = slot == 0 ? 0.0 : slot == 1 ? -1 : 1
          let open = fan * (1 + lift * 0.28)
          ServerCover(server: folders.server, item: cards[slot], plain: true)
            .frame(width: wide * 0.46, height: wide * 0.46 / 1.5)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).shadow(color: .black.opacity(0.3), radius: 5, y: 3)
            .rotationEffect(.degrees(side * 8 * open))
            .offset(x: side * wide * 0.23 * open, y: high * (0.44 - 0.3 * fan + (side == 0 ? 0 : 0.07) - lift * 0.06))
            .transition(.opacity.combined(with: .offset(y: high * 0.3)))
        }
        Pocket().fill(LinearGradient(colors: inks, startPoint: UnitPoint(x: 0.5, y: Pocket.tab), endPoint: .bottom))
          .overlay(Pocket().fill(LinearGradient(colors: [.white.opacity(0.12), .black.opacity(0.12)],
                                                startPoint: UnitPoint(x: 0.5, y: Pocket.tab), endPoint: .bottom)))
          .overlay(Pocket().stroke(LinearGradient(colors: [.white.opacity(0.42), .clear], startPoint: UnitPoint(x: 0.5, y: Pocket.tab),
                                                  endPoint: UnitPoint(x: 0.5, y: 0.8))))
      }
      .frame(width: wide, height: high)
      .animation(.spring(response: 0.38, dampingFraction: 0.62), value: pressed)
      .animation(.spring(response: 0.5, dampingFraction: 0.74), value: cards.count)
    }
    .overlay(alignment: .bottomLeading) {
      if !films.isEmpty {
        HStack(spacing: 5) {
          Image(systemName: "film").imageScale(.small)
          Text(verbatim: String(films.count) + (page?.n("more") == 1 ? "+" : ""))
        }.font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.9)).padding(.leading, 12).padding(.bottom, 9)
      }
    }
    .clipped()
    .task(id: item.s("ID")) { await folders.peek(item.s("ID")) }
  }
}

/// The picture of anything on a server: its poster, a frame of the film, the folder with its contents, or a printed cover.
struct ServerCover: View {
  @EnvironmentObject private var store: LibraryStore
  @EnvironmentObject private var remote: RemoteShelves
  let server: MediaServer
  let item: Record
  /// Folders inside a folder's cover stay simple instead of opening up themselves.
  var plain = false

  var body: some View {
    if !item.s("Poster").isEmpty { PosterImage(server: server, id: item.s("Poster"), title: item.s("Title"), folder: item.isFolder) }
    else if !item.s("Source").isEmpty {
      VideoCover(item: store.media.first { $0.s("url") == item.s("Source") } ?? RemoteTitle.standIn(server, item), fills: true)
    } else if item.isFolder && !plain { FolderCover(folders: remote.folders(server), item: item) }
    else { TitleCover(title: item.s("Title"), folder: item.isFolder) }
  }
}

private struct PosterImage: View {
  let server: MediaServer
  let id: String
  let title: String
  let folder: Bool
  @State private var late: (id: String, image: UIImage)?

  var body: some View {
    let image = PosterCache.saved(server, id) ?? late.flatMap { $0.id == id ? $0.image : nil }
    Color.clear.overlay {
      if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) }
      else { TitleCover(title: title, folder: folder) }
    }.clipped()
    .task(id: server.id + id) {
      guard PosterCache.saved(server, id) == nil else { return }
      // A busy server can refuse one of many pictures asked for at once, so ask again a little later.
      for wait in [0, 600, 2500] {
        if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
        if Task.isCancelled { return }
        if let image = await PosterCache.image(server, id) {
          withAnimation(.easeOut(duration: 0.26)) { late = (id, image) }
          return
        }
      }
    }
  }
}

/// Posters are kept in memory only, so scrolling back never reads the server again.
@MainActor
enum PosterCache {
  private static let cache: NSCache<NSString, UIImage> = {
    let cache = NSCache<NSString, UIImage>()
    cache.countLimit = 160
    return cache
  }()
  private static let gate = Turnstile(4)

  static func saved(_ server: MediaServer, _ id: String) -> UIImage? { cache.object(forKey: (server.id + id) as NSString) }

  static func image(_ server: MediaServer, _ id: String) async -> UIImage? {
    guard !id.isEmpty else { return nil }
    if let saved = saved(server, id) { return saved }
    return await gate.pass { @MainActor in
      if let saved = saved(server, id) { return saved }
      guard !Task.isCancelled, let image = try? await RemoteMedia.poster(server, id) else { return nil }
      cache.setObject(image, forKey: (server.id + id) as NSString)
      return image
    }
  }
}
