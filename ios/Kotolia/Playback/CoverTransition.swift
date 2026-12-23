import SwiftUI

/// The player can prepare behind the artwork, but it must not show through twice.
struct PictureDestination: Equatable, PreferenceKey {
  var frame = CGRect.zero
  var ready = false
  var fullscreen = false

  static let defaultValue = PictureDestination()
  static func reduce(value: inout Self, nextValue: () -> Self) {
    let next = nextValue()
    if !next.frame.isEmpty { value = next }
  }
}

struct CoverTransition<Content: View>: View {
  let opening: CoverOpening?
  let room: Color
  let finish: () -> Void
  @ViewBuilder var content: () -> Content
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var destination = PictureDestination()
  @State private var traveling = false
  @State private var arrived = false
  @State private var timeout = false
  @State private var revealed = false
  @State private var fadingCover = false

  private var canReveal: Bool { arrived && (destination.ready || timeout) }

  var body: some View {
    ZStack {
      if opening != nil {
        (destination.fullscreen ? Color.black : room)
          .ignoresSafeArea().opacity(traveling ? 1 : 0)
          .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.24), value: traveling)
      }
      content()
        .onPreferenceChange(PictureDestination.self) { target in
          if !target.frame.isEmpty { destination = target }
        }
        .opacity(opening == nil || revealed ? 1 : 0.001)
      if let opening, !reduceMotion {
        GeometryReader { geometry in
          let container = geometry.frame(in: .global)
          let rect = traveling ? destination.frame : opening.frame
          Image(uiImage: opening.image).resizable().scaledToFill()
            .frame(width: rect.width, height: rect.height)
            .clipShape(RoundedRectangle(cornerRadius: traveling ? (destination.fullscreen ? 0 : 18) : opening.featured ? 0 : 14, style: .continuous))
            .position(x: rect.midX - container.minX, y: rect.midY - container.minY)
            .opacity(fadingCover ? 0 : 1)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
      }
    }
    .allowsHitTesting(opening == nil || revealed)
    .task(id: opening != nil) {
      guard opening != nil else { return }
      // A cancelled presentation or a missing video pane must not strand the player.
      try? await Task.sleep(for: .milliseconds(900))
      if !Task.isCancelled && !revealed { finish() }
    }
    .task(id: !destination.frame.isEmpty) {
      guard opening != nil, !destination.frame.isEmpty else { return }
      do {
        // Give the source its own layout pass before starting the move.
        try await Task.sleep(for: .milliseconds(16))
        withAnimation(reduceMotion ? nil : .timingCurve(0.27, 0.02, 0.14, 1, duration: 0.42)) {
          traveling = true
        }
        if !reduceMotion { try await Task.sleep(for: .milliseconds(350)) }
        arrived = true
        try await Task.sleep(for: .milliseconds(260))
        timeout = true
      } catch { return }
    }
    .task(id: canReveal) {
      guard opening != nil, canReveal else { return }
      withAnimation(.easeOut(duration: 0.15)) { revealed = true }
      withAnimation(.easeInOut(duration: 0.16).delay(0.075)) { fadingCover = true }
      try? await Task.sleep(for: .milliseconds(245))
      if !Task.isCancelled { finish() }
    }
  }
}
