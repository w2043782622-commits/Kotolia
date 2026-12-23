import Foundation

enum AdapterScripts {
  private static let prefix = "webAdapter."
  private static let prefs = UserDefaults.standard

  static func installed() -> [String] {
    prefs.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) }
      .map { String($0.dropFirst(prefix.count)) }.sorted()
  }

  static func script(for host: String) -> String {
    prefs[enabled(host)] ? prefs[code(host)] : ""
  }

  /// Source and trust are separate entries. New or edited code always starts untrusted.
  static func code(_ host: String) -> Preference<String> { Preference(prefix + host, "") }
  static func enabled(_ host: String) -> Preference<Bool> { Preference("webEnabled." + host, false) }

  static func save(_ code: String, for host: String) {
    prefs[enabled(host)] = false
    prefs[self.code(host)] = code
  }

  static func remove(_ host: String) {
    prefs.remove(enabled(host))
    prefs.remove(code(host))
  }
}
