import SwiftUI

/// The lights are down while a film plays, in either appearance, and the walls take the film's colour.
struct FilmRoom: Equatable {
  var wall: Color
  var accent: Color

  /// The brightest thing in the room, and the ink that reads on it.
  let paper: Color
  let ink: Color

  init(_ tone: Ambient = Ambient()) {
    wall = tone.shade.blended(with: .black, 0.18)
    accent = tone.glow.blended(with: .white, 0.58)
    paper = tone.glow.blended(with: .white, 0.86)
    ink = tone.shade.blended(with: .black, 0.42)
  }
}

private struct FilmRoomKey: EnvironmentKey { static let defaultValue = FilmRoom() }
extension EnvironmentValues {
  var filmRoom: FilmRoom {
    get { self[FilmRoomKey.self] }
    set { self[FilmRoomKey.self] = newValue }
  }
}

private extension Color {
  func blended(with other: Color, _ amount: CGFloat) -> Color {
    func parts(_ color: Color) -> [CGFloat] {
      var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
      UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
      return [red, green, blue]
    }
    let mixed = zip(parts(self), parts(other)).map { $0 + ($1 - $0) * amount }
    return Color(red: mixed[0], green: mixed[1], blue: mixed[2])
  }
}

/// Light spilling from the screen onto the wall behind it.
struct FilmGlow: View {
  let media: MediaRecord
  let room: FilmRoom
  let fullscreen: Bool
  @EnvironmentObject private var store: LibraryStore
  @State private var light: UIImage?

  var body: some View {
    GeometryReader { frame in
      ZStack(alignment: .top) {
        room.wall
        if let light {
          Image(uiImage: light).resizable().interpolation(.high)
            .frame(width: frame.size.width * 1.25, height: frame.size.height * 0.62)
            .offset(x: -frame.size.width * 0.125)
            .frame(width: frame.size.width, alignment: .leading)
            .blur(radius: 48, opaque: true).opacity(0.62).transition(.opacity)
        }
        LinearGradient(stops: [.init(color: room.wall.opacity(0.30), location: 0), .init(color: room.wall.opacity(0.42), location: 0.32),
                               .init(color: room.wall, location: 0.58)], startPoint: .top, endPoint: .bottom)
        Color.black.opacity(fullscreen ? 1 : 0)
      }
    }
    .clipped().ignoresSafeArea().accessibilityHidden(true).allowsHitTesting(false)
    .animation(.easeInOut(duration: 0.32), value: fullscreen)
    .task(id: media.id) {
      let next = await VideoCover.light(media.row, revision: store.coverRevision)
      if !Task.isCancelled { withAnimation(.easeOut(duration: 0.7)) { light = next } }
    }
  }
}
