import Foundation

// Recovery uses the stable code. Only display time needs localized labels.
struct CoreFailure: LocalizedError {
  let raw: String
  let code: String
  let field: String?

  init(raw: String, code: String, field: String? = nil) {
    self.raw = raw
    self.code = code
    self.field = field
  }

  var errorDescription: String? {
    if code == "database_too_new" { return Self.label("Update Kotolia to open this library.") }
    if code.hasPrefix("database_") {
      return AppLanguage.text("Could not access the library. Check available storage and try again.")
    }
    if code == "model_required", raw.hasPrefix("Download this model first — ") { return Self.label(raw) }
    let fallback = AppLanguage.text("Something went wrong. Please try again.")
    guard !raw.isEmpty else { return fallback }
    return AppLanguage.bundle.localizedString(forKey: raw, value: fallback, table: "CoreMessages")
  }

  static func label(_ raw: String) -> String {
    guard !raw.isEmpty else { return raw }
    let prefix = "Download this model first — "
    if raw.hasPrefix(prefix) { return labelForKey(prefix) + raw.dropFirst(prefix.count) }
    let speaker = raw.hasPrefix("Speaker ") ? "Speaker " : AppLanguage.text("legacy_speaker")
    if raw.hasPrefix(speaker), Int(raw.dropFirst(speaker.count)) != nil {
      return labelForKey(speaker) + raw.dropFirst(speaker.count)
    }
    return labelForKey(raw)
  }

  private static func labelForKey(_ key: String) -> String {
    AppLanguage.bundle.localizedString(forKey: key, value: key, table: "CoreMessages")
  }
}

struct Problem: LocalizedError {
  var errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

// Only app-owned errors carry displayable text. System errors can include paths and URLs.
func failureMessage(_ error: Error) -> String {
  switch error {
  case is CoreFailure, is Problem, is CloudIssue:
    return error.localizedDescription
  case let failure as ServerFailure:
    return failure.label
  case is URLError:
    return AppLanguage.text("Could not connect. Check your network and try again.")
  case let failure as CocoaError where failure.isFileError:
    return AppLanguage.text("Could not access the file. Check permissions and available storage.")
  default:
    return AppLanguage.text("Something went wrong. Please try again.")
  }
}
