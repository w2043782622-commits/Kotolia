import Foundation

@MainActor
enum LibraryStartup {
  static func prepareDirectories(_ manager: FileManager) throws {
    for path in ["media", "incoming", "models"] {
      var url = Core.root.appending(path: path)
      try manager.createDirectory(at: url, withIntermediateDirectories: true)
      if path != "media" {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
      }
    }
  }

  static func migrateTranslationSettings(cloudEnabled: Bool) async throws {
    guard !UserDefaults.standard[.sharedTranslation] else { return }
    if cloudEnabled {
      guard let profile = try await CloudVault.shared.profile() else { throw CloudIssue.storage }
      SubtitlePreferences().shareTranslationSettings(legacy: profile.options)
    } else {
      SubtitlePreferences().shareTranslationSettings(legacy: nil)
    }
  }
}
