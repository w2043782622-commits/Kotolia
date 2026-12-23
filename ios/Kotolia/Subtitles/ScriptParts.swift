import SwiftUI

/// Which language to read is one touch away.
struct LanguageSwitch: View {
  @Binding var mode: String

  var body: some View {
    Picker("Subtitle display", selection: $mode) {
      Text("Bilingual").tag("bilingual")
      Text("translation").tag("translation")
      Text("Original").tag("original")
    }
    .pickerStyle(.segmented).frame(maxWidth: 300).accessibilityIdentifier("subtitles.languages")
  }
}

/// Bars that move while speech is being turned into text.
struct ListeningBars: View {
  @Environment(\.accessibilityReduceMotion) private var still

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { clock in
      let time = clock.date.timeIntervalSinceReferenceDate
      HStack(spacing: 3) {
        ForEach(0..<4, id: \.self) { index in
          Capsule().fill(Palette.coral)
            .frame(width: 3, height: still ? 10 : 10 + 6 * sin(time * (7.4 - Double(index) * 1.3) + Double(index)))
        }
      }.frame(width: 21, height: 18)
    }.accessibilityHidden(true)
  }
}

/// A film without a script yet.
struct EmptyScript<Create: View>: View {
  let hint: String
  let enabled: Bool
  let load: () -> Void
  @ViewBuilder let create: () -> Create

  var body: some View {
    VStack(spacing: 14) {
      Text(hint).font(.title3.weight(.medium)).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.86)).padding(.bottom, 8)
      create()
      Button("Import SRT", action: load).buttonStyle(RoomButton(quiet: true)).disabled(!enabled)
    }
    .frame(maxWidth: 420).padding(.horizontal, 24).padding(.vertical, 32).frame(maxWidth: .infinity)
  }
}

/// The one thing to do next is the brightest thing in the room. Both kinds take their colours from the film.
struct RoomButton: ButtonStyle {
  var quiet = false
  @Environment(\.isEnabled) private var enabled
  @Environment(\.filmRoom) private var room
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(quiet ? .body.weight(.semibold) : .headline).foregroundStyle(quiet ? room.paper : room.ink)
      .padding(.horizontal, 24).frame(minHeight: quiet ? 46 : 52)
      .background(quiet ? room.accent.opacity(0.2) : room.paper, in: Capsule()).opacity(enabled ? 1 : 0.45)
      .scaleEffect(configuration.isPressed ? 0.96 : 1)
      .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
  }
}

extension View {
  /// Lines dissolve at both ends instead of being cut by an edge.
  func dissolvingEdges() -> some View {
    mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.05),
                                .init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
                        startPoint: .top, endPoint: .bottom))
  }
}
