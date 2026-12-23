import SwiftUI

/// Leaves its content alone until the key changes. The player redraws with every beat of its clock,
/// and an open menu that is built again each time dims for a moment.
struct Steady<Key: Equatable, Content: View>: View {
  let key: Key
  @ViewBuilder let content: () -> Content

  init(_ key: Key, @ViewBuilder content: @escaping () -> Content) {
    self.key = key
    self.content = content
  }

  var body: some View { Held(key: key, content: content).equatable() }

  private struct Held: View, Equatable {
    let key: Key
    let content: () -> Content
    var body: some View { content() }
    static func == (left: Held, right: Held) -> Bool { left.key == right.key }
  }
}
