import Foundation

/// Model choices depend on saved settings, the active provider and the current subtitle version.
@MainActor
protocol ModelHost: DownloadHost {
  var preferences: SubtitlePreferences { get }
  var cloudEnabled: Bool { get }
  var canAutoTranslate: Bool { get }
  var subtitleVersion: SubtitleVersion { get }
  var playbackDuration: Int { get }
  var hasActiveTask: Bool { get }
  var taskLabel: String { get set }
  func setCloudEnabled(_ enabled: Bool)
  func perform(_ kind: LibraryTask, _ label: String, translating: Bool, _ work: @escaping () async throws -> Void)
}

extension ModelHost {
  var autoTranslate: Bool { preferences.autoTranslate }

  func perform(_ kind: LibraryTask, _ label: String, _ work: @escaping () async throws -> Void) {
    perform(kind, label, translating: false, work)
  }
}
