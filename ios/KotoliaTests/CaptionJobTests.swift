import XCTest
@testable import Kotolia

final class CaptionJobTests: XCTestCase {
  private func job(_ options: RecognitionOptions, bilingual: Bool, cloud: Bool) -> CaptionJob {
    let version = SubtitleVersion([
      "watch": 1, "run": "source", "edition": "saved", "watchLanguage": "ja",
      "recognizedWindows": [["anchor": 0, "end": 1000]]
    ])
    return CaptionJob(start: CaptionStart(position: 0, bilingual: bilingual), options: options, version: version,
                      cloudEnabled: cloud, overlap: true, model: "asr", vad: "vad", llm: "model", backend: "cpu", prompt: "")
  }

  func testResumeKeepsRecognitionIdentityAndLanguage() {
    let resumed = job(.init(), bilingual: true, cloud: true)
    XCTAssertEqual(resumed.resumeRun, "source")
    XCTAssertEqual(resumed.edition, "saved")
    XCTAssertEqual(resumed.language(default: "auto"), "ja")
    XCTAssertEqual(resumed.prior.count, 1)
    XCTAssertTrue(resumed.cloud)
    XCTAssertFalse(resumed.localTranslation)
  }

  func testFreshEditionIgnoresPriorWindowsAndHonorsOverrides() {
    let fresh = job(.init(language: "en", fresh: true), bilingual: true, cloud: false)
    XCTAssertEqual(fresh.resumeRun, "")
    XCTAssertNotEqual(fresh.edition, "saved")
    XCTAssertTrue(fresh.prior.isEmpty)
    XCTAssertEqual(fresh.language(default: "auto"), "en")
    XCTAssertTrue(fresh.localTranslation)
    let original = job(.init(), bilingual: false, cloud: true)
    XCTAssertFalse(original.localTranslation || original.cloud)
  }
}
