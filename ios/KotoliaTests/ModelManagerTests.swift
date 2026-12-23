import XCTest
@testable import Kotolia

final class ModelManagerTests: XCTestCase {
  func testResumeIgnoresCallbacksFromPreviousArtifactOrVerification() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let legacy = PackDownload(id: "daily", total: 300, bytes: 125, paused: true)
    defaults.set(try JSONEncoder().encode(legacy), forKey: "pausedModelPack")
    var manager = ModelManager(defaults)
    XCTAssertEqual(manager.begin("daily", remaining: 200, automatic: true), 100)
    XCTAssertEqual(manager.download?.bytes, 125)
    let old = manager.beginTransfer()
    let current = manager.beginTransfer()
    XCTAssertEqual(manager.received(150, for: current), 0.5)
    XCTAssertNil(manager.received(180, for: old))
    manager.verifying(true)
    XCTAssertNil(manager.received(210, for: current))
    manager.finish(applied: false)
    let checkpoint = try XCTUnwrap(ModelManager(defaults).download)
    XCTAssertTrue(checkpoint.paused)
    XCTAssertFalse(checkpoint.verifying)
    XCTAssertEqual(checkpoint.bytes, 150)
    XCTAssertEqual(checkpoint.automatic, true)
    manager.discardPaused()
    XCTAssertNil(ModelManager(defaults).download)
  }

  func testApplyingAnotherSelectionRestoresSuspendedSetup() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var manager = ModelManager(defaults)
    XCTAssertEqual(manager.begin("prepare:voice", remaining: 300, automatic: false), 0)
    manager.finishArtifact(200)
    manager.finish(applied: false)
    XCTAssertEqual(manager.begin("select:text", remaining: 12, automatic: false), 0)
    XCTAssertTrue(try XCTUnwrap(ModelManager(defaults).download).paused)
    manager.discardPaused()
    XCTAssertEqual(manager.download?.id, "select:text")
    manager.finish(applied: true)
    XCTAssertEqual(manager.download?.id, "prepare:voice")
    XCTAssertEqual(ModelManager(defaults).download?.bytes, 200)
    XCTAssertEqual(manager.begin("prepare:voice", remaining: 0, automatic: false), 300)
    manager.finish(applied: true)
    XCTAssertNil(ModelManager(defaults).download)
  }
}
