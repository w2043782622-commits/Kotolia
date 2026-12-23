import CryptoKit
import Foundation
import KotoliaAudio

enum Core {
  static let root: URL = {
    #if DEBUG && targetEnvironment(simulator)
      // Test movies, models and diagnostics belong to one launch. Prune only
      // previous UI-test runs, including after an interrupted test.
      let tests = URL.temporaryDirectory.appending(path: "ViewingTests", directoryHint: .isDirectory)
      let active = UUID().uuidString
      Task.detached(priority: .utility) {
        let files = FileManager.default
        guard let runs = try? files.contentsOfDirectory(atPath: tests.path) else { return }
        for run in runs where run != active && UUID(uuidString: run) != nil {
          try? files.removeItem(at: tests.appending(path: run))
        }
      }
      if ProcessInfo.processInfo.arguments.contains("-viewingTest") {
        return tests.appending(path: active, directoryHint: .isDirectory)
      }
    #endif
    return .applicationSupportDirectory
  }()
  // Separate the optional biometric cache from backup-eligible captions.
  // Playback and recognition remain available even if exclusion fails.
  private static let privateVoicesReady = prepareVoiceDirectory(in: root)

  static func prepareVoiceDirectory(in root: URL) -> Bool {
    var directory = root.appending(path: "voices", directoryHint: .isDirectory)
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      var attributes = URLResourceValues()
      attributes.isExcludedFromBackup = true
      try directory.setResourceValues(attributes)
      directory.removeAllCachedResourceValues()
      return try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
    } catch { return false }
  }

  static func call(_ op: String, _ args: Record = [:], original: OriginalVideo? = nil) async throws -> Record {
    let data = try await response(op, args, original: original)
    return try decode(data, op: op)
  }

  static func call(_ command: CoreCommand, original: OriginalVideo? = nil) async throws -> Record {
    try await call(command.op, command.args, original: original)
  }

  /// The timeline poll dominates large subtitle responses. Compare a short,
  /// process-local digest before constructing thousands of Swift dictionaries.
  static func changedStudio(_ id: String, since digest: Data?) async throws -> (Record, Data)? {
    let data = try await response("studio", ["id": id], original: nil)
    let next = Data(SHA256.hash(data: data))
    guard next != digest else { return nil }
    return (try decode(data, op: "studio"), next)
  }

  private static func response(_ op: String, _ args: Record, original: OriginalVideo?) async throws -> Data {
    var args = args
    if ["studio", "import", "save"].contains(op), args["target"] == nil {
      args["target"] = SubtitlePreferences().target
    }
    if op == "translate" || op == "listen" || op == "watch" {
      args["idleMinutes"] = UserDefaults.standard[.translationIdleMinutes]
      args["prefixCacheMiB"] = UserDefaults.standard[.prefixCacheMiB]
    }
    let payload = try JSONSerialization.data(
      withJSONObject: args.merging(["op": op, "privateVoicesReady": privateVoicesReady]) { _, new in new })
    return try await Task.detached {
      Diagnostics.start()
      let file = try original.map { try FileHandle(forReadingFrom: $0.url) }
      defer {
        try? file?.close()
        withExtendedLifetime(original) {}
      }
      let length = try file?.seekToEnd() ?? 0
      guard length <= Int64.max else { throw Problem(AppLanguage.text("Invalid video size")) }
      guard let result = kt_call_media(root.path, String(decoding: payload, as: UTF8.self),
                                       file?.fileDescriptor ?? -1, 0, Int64(length)) else {
        throw Problem(AppLanguage.text("Not enough memory"))
      }
      defer { kt_free(result) }
      return Data(bytes: result, count: strlen(result))
    }.value
  }

  private static func decode(_ data: Data, op: String) throws -> Record {
    guard let result = try JSONSerialization.jsonObject(with: data) as? Record else {
      throw Problem(AppLanguage.text("Unable to read data"))
    }
    if let error = result["error"] as? String {
      let code = result.s("errorCode")
      // Only the local validator returns a static reserved-field name. Never
      // use a remote response or an arbitrary request key as a UI message.
      let field = op == "cloudProfile" && code == "cloud_options" ? result["errorField"] as? String : nil
      throw CoreFailure(raw: error, code: code, field: field)
    }
    return result
  }
}
