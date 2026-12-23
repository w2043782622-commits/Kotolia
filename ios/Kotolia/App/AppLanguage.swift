import Foundation

enum AppLanguage: String, CaseIterable {
  case system, chinese = "zh-Hans", english = "en", japanese = "ja"

  var locale: Locale {
    self == .system ? .autoupdatingCurrent : Locale(identifier: rawValue)
  }

  // SwiftUI reads the environment. Messages produced by the store, UIKit
  // and the shared core need the same localization outside the view tree.
  static var bundle: Bundle {
    let language = UserDefaults.standard[.appLanguage]
    guard language != .system,
          let url = Bundle.main.url(forResource: language.rawValue, withExtension: "lproj"),
          let localized = Bundle(url: url) else { return .main }
    return localized
  }

  static func text(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: bundle)
  }
}
