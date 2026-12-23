import Foundation

/// A page above the library's front page.
enum LibraryPage: Hashable {
  case series(String)
  case show(RemoteShow)
  case categories(String)
  case folder(FolderLevel)

  @MainActor func leads(to other: LibraryPage) -> Bool {
    if case .folder(let mine) = self, case .folder(let next) = other { return mine.server.id == next.server.id && mine.id == next.id }
    return self == other
  }
}

/// The way from the front page to where one is now. Every deeper page is one step on it, so going back
/// always retraces the way in.
@MainActor
final class LibraryPages: ObservableObject {
  @Published var stack = [LibraryPage]()
  private var moved = -Double.infinity
  private let clock: () -> Double

  init(clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) { self.clock = clock }

  func open(_ page: LibraryPage) {
    // A second tap lands on the page that is already leaving.
    if stack.last?.leads(to: page) == true || clock() - moved < 0.32 { return }
    moved = clock()
    stack.append(page)
  }

  /// Go up to the folder this many steps below its server, or to the front page.
  func up(to depth: Int) {
    let target = stack.lastIndex { if case .folder(let level) = $0 { return level.trail.count == depth } else { return false } }
    stack.removeLast(stack.count - 1 - (target ?? -1))
  }

  func keepSeries(_ known: Set<String>) {
    if let lost = stack.firstIndex(where: { if case .series(let id) = $0 { return !known.contains(id) } else { return false } }) {
      stack.removeSubrange(lost...)
    }
  }
}
