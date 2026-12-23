import XCTest
@testable import Kotolia

final class PreferencesTests: XCTestCase {
  private let suite = "PreferencesTests"
  private var defaults: UserDefaults!

  override func setUpWithError() throws {
    defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defaults.removePersistentDomain(forName: suite)
  }
  override func tearDown() { defaults.removePersistentDomain(forName: suite) }

  func testKeysAndStoredTypesMatchExistingInstallations() {
    for (key, value) in [
      "font": 24.0, "contextLines": 4, "videoLimit": 2, "splitOverlappingSpeech": true, "inlinePlayer": "NO",
      "librarySort": "By title", "asr": "model", "season:server:show": "season", "libraryRecentQueries": ["one"],
    ] as [String: Any] { defaults.set(value, forKey: key) }
    XCTAssertEqual(defaults[.font], 24)
    XCTAssertEqual(defaults[.contextLines], 4)
    XCTAssertEqual(defaults[.videoLimit], 2)
    XCTAssertTrue(defaults[.splitOverlap])
    // Launch arguments arrive as text.
    XCTAssertFalse(defaults[.inlinePlayer])
    XCTAssertEqual(defaults[.librarySort], .title)
    XCTAssertEqual(defaults[.model("asr")], "model")
    XCTAssertEqual(defaults[.lastSeason(server: "server", show: "show")], "season")
    XCTAssertEqual(defaults[.recentQueries], ["one"])
  }

  func testMissingValuesUseDefaultsAndNilRemovesAValue() {
    XCTAssertEqual(defaults[.target], "zh-CN")
    XCTAssertTrue(defaults[.autoTranslate])
    XCTAssertNil(defaults[.translationPrompt])
    defaults[.translationPrompt] = ""
    XCTAssertEqual(defaults[.translationPrompt], "")
    defaults[.translationPrompt] = nil
    XCTAssertFalse(defaults.contains(.translationPrompt))
  }
}
