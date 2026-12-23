import Foundation

// What a feature may use without seeing the rest of the app. LibraryStore implements these contracts.
// Views read the store from the environment. Workers take the smallest contract that fits.

/// Transient notes and work that reports its own failures.
@MainActor
protocol Messenger: AnyObject {
  var note: String { get set }
  func launch(_ work: @escaping () async throws -> Void)
}

/// The library snapshot and the actions that replace it.
@MainActor
protocol LibraryAccess: Messenger {
  var state: LibrarySnapshot { get }
  func reload() async throws
}

extension LibraryAccess {
  var media: [Record] { state.media }
  var models: [ModelRecord] { state.models }
  var playableMedia: [Record] { media + state.streams }

  func change(_ command: CoreCommand) {
    launch {
      _ = try await Core.call(command)
      try await self.reload()
    }
  }
}
