import SwiftUI

extension Dictionary where Key == String, Value == Any {
  /// The whole film was listened to and nobody spoke in it.
  var heardNothing: Bool {
    guard list("rows").isEmpty, let run = list("runs").first(where: { $0.identifier == s("run") }) else { return false }
    return run.n("watch") == 1 && run.s("status") == "done"
  }
}

/// Work that stopped part of the way: how far it came, and one touch to go on from there.
struct RestCard: View {
  let title: String
  let detail: String
  let amount: Double
  let action: String
  let identifier: String
  let resume: () -> Void
  @EnvironmentObject private var store: LibraryStore

  var body: some View {
    HStack(spacing: 12) {
      RestRing(amount: amount)
      VStack(alignment: .leading, spacing: 1) {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
        if !detail.isEmpty { Text(detail).font(.footnote.monospacedDigit()).foregroundStyle(.white.opacity(0.7)) }
      }.accessibilityElement(children: .combine)
      Spacer(minLength: 0)
      Button(action, action: resume).buttonStyle(RestButton()).disabled(store.hasActiveTask).accessibilityIdentifier(identifier)
    }.statusCard()
  }
}

private struct RestRing: View {
  let amount: Double
  @Environment(\.filmRoom) private var room
  @Environment(\.accessibilityReduceMotion) private var still
  @State private var drawn = 0.0

  var body: some View {
    ZStack {
      Circle().stroke(.white.opacity(0.16), lineWidth: 3)
      Circle().trim(from: 0, to: drawn).stroke(room.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
      Image(systemName: "pause.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(room.paper)
    }
    .frame(width: 34, height: 34).padding(.vertical, 5).accessibilityHidden(true)
    .onAppear { withAnimation(still ? nil : .easeOut(duration: 0.7)) { drawn = amount } }
    .onChange(of: amount) { value in withAnimation(still ? nil : .easeOut(duration: 0.4)) { drawn = value } }
  }
}

private struct RestButton: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  @Environment(\.filmRoom) private var room
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.subheadline.weight(.semibold)).foregroundStyle(room.ink).lineLimit(1)
      .padding(.horizontal, 16).frame(minHeight: 36).background(room.paper, in: Capsule())
      .frame(minHeight: 44).contentShape(Rectangle()).opacity(enabled ? 1 : 0.45)
      .scaleEffect(configuration.isPressed ? 0.96 : 1)
      .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
  }
}

extension View {
  func statusCard() -> some View {
    padding(.horizontal, 14).padding(.vertical, 8)
      .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous)).padding(.top, 4)
  }
}
