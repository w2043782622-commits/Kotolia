import SwiftUI

/// One saved option with its key, type and default.
struct Preference<Value> {
  let key: String
  let fallback: Value

  init(_ key: String, _ fallback: Value) {
    self.key = key
    self.fallback = fallback
  }
}

// Every key in the standard defaults. Keys and stored types are a contract with existing installations.
extension Preference where Value == Bool {
  static var autoTranslate: Self { Self("autoTranslate", true) }
  static var follow: Self { Self("follow", true) }
  static var promptEnabled: Self { Self("promptEnabled", false) }
  static var sharedTranslation: Self { Self("sharedTranslationV1", false) }
  static var splitOverlap: Self { Self("splitOverlappingSpeech", false) }
  static var splitOverlapPending: Self { Self("splitOverlapPending", false) }
  static var cloudEnabled: Self { Self("cloudTranslationEnabled", false) }
  static var swipeToSeek: Self { Self("swipeToSeek", true) }
  static var autoPlayNext: Self { Self("autoPlayNext", true) }
  static var autoRotateFullscreen: Self { Self("autoRotateFullscreen", true) }
  static var inlinePlayer: Self { Self("inlinePlayer", true) }
  static var blockAds: Self { Self("blockAds", false) }
  static var exploreTabs: Self { Self("exploreTabs", true) }
}

extension Preference where Value == Int {
  static var videoLimit: Self { Self("videoLimit", 3) }
  static var segmentLimit: Self { Self("segmentLimit", 6) }
  static var globalRequestLimit: Self { Self("globalRequestLimit", 32) }
  static var translationIdleMinutes: Self { Self("translationIdleMinutes", 10) }
  static var prefixCacheMiB: Self { Self("prefixCacheMiB", 64) }
  static var contextLines: Self { Self("contextLines", 10) }
}

extension Preference where Value == Double {
  static var font: Self { Self("font", 18) }
  static var holdSpeed: Self { Self("holdSpeed", 3) }
}

extension Preference where Value == String {
  static var theme: Self { Self("theme", "system") }
  static var language: Self { Self("language", "auto") }
  static var target: Self { Self("target", "zh-CN") }
  static var style: Self { Self("style", "natural") }
  static var subtitleMode: Self { Self("subtitleMode", "bilingual") }
  static var networkFolder: Self { Self("networkFolder", "") }
}

/// Absent until the user or the app stores a value.
extension Preference where Value == String? {
  static var translationPrompt: Self { Self("translationPrompt", nil) }
  static var previousLocalPrompt: Self { Self("previousLocalPrompt", nil) }
  static var modelPack: Self { Self("modelPack", nil) }
  static var transientPreview: Self { Self("transientPreview", nil) }
  static var finishedPreview: Self { Self("finishedPreview", nil) }
  /// The chosen model of one category, such as "asr" or "vad".
  static func model(_ category: String) -> Self { Self(category, nil) }
  static func lastSeason(server: String, show: String) -> Self { Self("season:" + server + ":" + show, nil) }
}

extension Preference where Value == Data {
  static var subtitlePlacement: Self { Self("subtitlePlacement", Data()) }
}

extension Preference where Value == Data? {
  static var pausedModelPack: Self { Self("pausedModelPack", nil) }
  static var pendingCloudRetries: Self { Self("pendingCloudRetries", nil) }
}

extension Preference where Value == [String] {
  static var hiddenBookmarks: Self { Self("hiddenBookmarks", []) }
  static var recentQueries: Self { Self("libraryRecentQueries", []) }
}

extension Preference where Value == [[String: String]] {
  static var browserTabs: Self { Self("browserTabs", []) }
}

extension Preference where Value == AppLanguage {
  static var appLanguage: Self { Self("appLanguage", .system) }
}
extension Preference where Value == LibrarySort {
  static var librarySort: Self { Self("librarySort", .added) }
}
extension Preference where Value == SearchEngine {
  static var searchEngine: Self { Self("searchEngine", .Bing) }
}
extension Preference where Value == TranslationBackend {
  static var translationBackend: Self { Self("translationBackend", .metal) }
}
extension Preference where Value == ScreenDirection {
  /// Read through `ScreenDirection.saved`, which also honors the older rotation switch.
  static var fullscreenDirection: Self { Self("fullscreenDirection", .video) }
}

extension UserDefaults {
  // Use the typed readers so launch arguments keep their usual text conversion.
  subscript(_ preference: Preference<Bool>) -> Bool {
    get { object(forKey: preference.key) == nil ? preference.fallback : bool(forKey: preference.key) }
    set { set(newValue, forKey: preference.key) }
  }
  subscript(_ preference: Preference<Int>) -> Int {
    get { object(forKey: preference.key) == nil ? preference.fallback : integer(forKey: preference.key) }
    set { set(newValue, forKey: preference.key) }
  }
  subscript(_ preference: Preference<Double>) -> Double {
    get { object(forKey: preference.key) == nil ? preference.fallback : double(forKey: preference.key) }
    set { set(newValue, forKey: preference.key) }
  }
  subscript(_ preference: Preference<String>) -> String {
    get { string(forKey: preference.key) ?? preference.fallback }
    set { set(newValue, forKey: preference.key) }
  }
  subscript(_ preference: Preference<String?>) -> String? {
    get { string(forKey: preference.key) }
    set { set(newValue, forKey: preference.key) }
  }
  subscript(_ preference: Preference<Data>) -> Data {
    get { data(forKey: preference.key) ?? preference.fallback }
    set { set(newValue, forKey: preference.key) }
  }
  subscript(_ preference: Preference<Data?>) -> Data? {
    get { data(forKey: preference.key) }
    set { set(newValue, forKey: preference.key) }
  }
  subscript(_ preference: Preference<[String]>) -> [String] {
    get { stringArray(forKey: preference.key) ?? preference.fallback }
    set { set(newValue, forKey: preference.key) }
  }
  subscript(_ preference: Preference<[[String: String]]>) -> [[String: String]] {
    get { array(forKey: preference.key) as? [[String: String]] ?? preference.fallback }
    set { set(newValue, forKey: preference.key) }
  }
  subscript<Value: RawRepresentable>(_ preference: Preference<Value>) -> Value where Value.RawValue == String {
    get { string(forKey: preference.key).flatMap(Value.init(rawValue:)) ?? preference.fallback }
    set { set(newValue.rawValue, forKey: preference.key) }
  }
  func remove<Value>(_ preference: Preference<Value>) { removeObject(forKey: preference.key) }
  func contains<Value>(_ preference: Preference<Value>) -> Bool { object(forKey: preference.key) != nil }
}

extension AppStorage {
  init(_ preference: Preference<Bool>) where Value == Bool {
    self.init(wrappedValue: preference.fallback, preference.key)
  }
  init(_ preference: Preference<Int>) where Value == Int {
    self.init(wrappedValue: preference.fallback, preference.key)
  }
  init(_ preference: Preference<Double>) where Value == Double {
    self.init(wrappedValue: preference.fallback, preference.key)
  }
  init(_ preference: Preference<String>) where Value == String {
    self.init(wrappedValue: preference.fallback, preference.key)
  }
  init(_ preference: Preference<String?>) where Value == String? {
    self.init(preference.key)
  }
  init(_ preference: Preference<Data>) where Value == Data {
    self.init(wrappedValue: preference.fallback, preference.key)
  }
  init(_ preference: Preference<Value>) where Value: RawRepresentable, Value.RawValue == String {
    self.init(wrappedValue: preference.fallback, preference.key)
  }
}
