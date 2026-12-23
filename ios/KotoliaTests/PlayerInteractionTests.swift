import UIKit
import XCTest
@testable import Kotolia

final class PlayerInteractionTests: XCTestCase {
  func testPlayerPanesKeepTheSameGeometryInPortraitLandscapeAndAcrossFolds() {
    let portrait = PlaybackPaneLayout(page: CGSize(width: 408, height: 840), spread: nil, crease: nil)
    XCTAssertFalse(portrait.wide)
    XCTAssertEqual(portrait.picture, CGSize(width: 384, height: 216))
    XCTAssertNil(portrait.paneWidth)
    XCTAssertNil(portrait.paneHeight)

    let page = CGSize(width: 800, height: 240)
    let landscape = PlaybackPaneLayout(page: page, spread: nil, crease: nil)
    XCTAssertTrue(landscape.wide)
    XCTAssertEqual(landscape.picture.width, 448, accuracy: 0.001)
    XCTAssertEqual(landscape.picture.height, 240)
    let book = PlaybackPaneLayout(page: page, spread: Spread(seam: 400, margin: 8), crease: nil)
    XCTAssertTrue(book.wide)
    XCTAssertEqual(book.paneWidth, 400)
    XCTAssertEqual(book.picture, CGSize(width: 368, height: 207))
    let folded = PlaybackPaneLayout(page: page, spread: nil, crease: CGRect(x: 0, y: 120, width: 800, height: 6))
    XCTAssertFalse(folded.wide)
    XCTAssertEqual(folded.paneHeight, 120)
    XCTAssertEqual(folded.picture, CGSize(width: 776, height: 112))
  }

  func testPlayerPanesAcceptTransientBoundsSmallerThanTheMargins() {
    for size in [CGSize.zero, CGSize(width: 12, height: 100), CGSize(width: CGFloat.infinity, height: 120)] {
      XCTAssertEqual(PlaybackPaneLayout(page: size, spread: nil, crease: nil).picture, .zero)
    }
    let page = CGSize(width: 400, height: 800)
    let book = PlaybackPaneLayout(page: page, spread: Spread(seam: 24, margin: 8), crease: nil)
    XCTAssertEqual(book.picture, .zero)
    let folded = PlaybackPaneLayout(page: page, spread: nil, crease: CGRect(x: 0, y: -2, width: 400, height: 6))
    XCTAssertEqual(folded.paneHeight, 0)
    XCTAssertEqual(folded.picture, CGSize(width: 376, height: 0))
  }

  @MainActor
  func testAllServerSymbolsResolve() {
    for kind in ServerKind.allCases {
      XCTAssertNotNil(UIImage(systemName: kind.symbol), kind.rawValue)
    }
  }

  func testFastPlaybackKeepsTheRequestedSpeedAndWindowTimeline() throws {
    XCTAssertEqual(PlaybackSpeed.hold(8), 8)
    XCTAssertTrue(PlaybackSpeed.presets.contains(8))
    XCTAssertEqual(PlaybackSpeed.hold(3), 3)
    XCTAssertEqual(PlaybackSpeed.parse("3"), 3)
    let parts = (0..<12).map { ["sequence": $0, "duration": 2000] }
    let plan: Record = ["parts": [[:]] + parts + parts, "fragmented": true, "split": 13]
    let source = try XCTUnwrap(HLSWindows(endpoint: "http://127.0.0.1:1234/test/index.m3u8", plan: plan))
    let first = try XCTUnwrap(source.window(at: 4500))
    XCTAssertEqual(first.start, 4000)
    XCTAssertEqual(first.end, 14000)
    XCTAssertEqual(first.video.first?.initialization, 0)
    XCTAssertEqual(first.audio.first?.index, 15)
    XCTAssertEqual(source.window(at: first.end)?.start, first.end)
    XCTAssertNil(source.window(at: 24000))
    XCTAssertNil(HLSWindows(endpoint: "https://example.org/index.m3u8", plan: plan))
  }

  func testSwipeKeepsTouchOriginAndClampsBothEndsAndLongMovies() throws {
    XCTAssertNil(SeekPreview(origin: 100, duration: 0, delta: 30, width: 320))
    XCTAssertNil(SeekPreview(origin: 100, duration: 5000, delta: 30, width: 0))
    let forward = try XCTUnwrap(SeekPreview(origin: 20000, duration: 7200000, delta: 400, width: 400))
    XCTAssertEqual(forward.target, 140000)
    XCTAssertEqual(SeekPreview(origin: 20000, duration: 7200000, delta: -400, width: 400)?.target, 0)
    XCTAssertEqual(SeekPreview(origin: 4900, duration: 5000, delta: 40, width: 400)?.target, 5000)
    XCTAssertEqual(SeekPreview(origin: 1000, duration: 60000, delta: 80, width: 400)?.target, 3000)
  }

  func testPicturePinchAnchorsFocusAndClampsLetterboxPan() {
    let screen = CGSize(width: 400, height: 800)
    let initial = PictureTransform.offset(.zero, focus: CGPoint(x: 70, y: 80), motion: CGSize(width: 10, height: 12),
                                          factor: 2, zoom: 2, viewport: screen, aspect: 16 / 9)
    XCTAssertEqual(initial, CGSize(width: -60, height: 0))
    let edge = PictureTransform.offset(initial, focus: .zero, motion: CGSize(width: 800, height: 800),
                                       factor: 1, zoom: 2, viewport: screen, aspect: 16 / 9)
    XCTAssertEqual(edge, CGSize(width: 200, height: 0))
    XCTAssertEqual(PictureTransform.offset(edge, focus: .zero, motion: .zero, factor: 0.5, zoom: 1,
                                           viewport: screen, aspect: 16 / 9), .zero)
  }

  func testEdgeAndVerticalPansStayAvailableToSystem() {
    let horizontal = CGPoint(x: 80, y: 4)
    XCTAssertFalse(SeekPreview.allowsPan(start: 20, width: 350, velocity: horizontal))
    XCTAssertFalse(SeekPreview.allowsPan(start: 330, width: 350, velocity: horizontal))
    XCTAssertFalse(SeekPreview.allowsPan(start: 180, width: 350, velocity: CGPoint(x: 1, y: 40)))
    XCTAssertFalse(SeekPreview.allowsPan(start: 180, width: 350, velocity: CGPoint(x: 18, y: 16)))
    XCTAssertTrue(SeekPreview.allowsPan(start: 180, width: 350, velocity: horizontal))
  }

  func testSubtitleBoxResizesMovesAndRemainsInsideEveryPane() throws {
    let portrait = CGSize(width: 350, height: 190)
    let prefs = SubtitlePlacement()
    let resized = prefs.resized(by: CGSize(width: -80, height: -25), in: portrait)
    XCTAssertLessThan(resized.width, prefs.width)
    XCTAssertGreaterThan(resized.height, prefs.height)
    let moved = resized.moved(by: CGSize(width: -500, height: -500), in: portrait)
    let data = try JSONEncoder().encode(moved)
    XCTAssertEqual(try JSONDecoder().decode(SubtitlePlacement.self, from: data), moved)
    XCTAssertEqual(moved.frame(in: portrait).origin, .zero)
    for space in [portrait, CGSize(width: 640, height: 320), CGSize(width: 95, height: 35)] {
      let frame = moved.frame(in: space)
      XCTAssertTrue(CGRect(origin: .zero, size: space).contains(frame))
      let opposite = moved.moved(by: CGSize(width: 1000, height: 1000), in: space).frame(in: space)
      XCTAssertEqual(opposite.maxX, space.width, accuracy: 0.01)
      XCTAssertEqual(opposite.maxY, space.height, accuracy: 0.01)
      let full = moved.resized(by: CGSize(width: 1000, height: -1000), in: space)
      XCTAssertEqual(full.frame(in: space).size, space)
    }
  }

  func testBilingualOverlapFitsPhoneAndFoldedPanes() {
    let text = "潮水涨起来了。\nThe tide is coming in.\n赶快回来！\nCome back now!"
    for width: CGFloat in [320, 375, 390, 430] {
      for controls in [true, false] {
        let size = CGSize(width: width - 16, height: width * 9 / 16 - (controls ? 106 : 16))
        let layout = SubtitleTextLayout(text: text, fontSize: 30, placement: SubtitlePlacement(),
                                        area: size, adjusting: false)
        XCTAssertTrue(CGRect(origin: .zero, size: size).contains(layout.frame))
        XCTAssertLessThanOrEqual(layout.measuredHeight, layout.frame.height + 1)
        XCTAssertGreaterThanOrEqual(layout.fontSize, 12)
      }
    }
  }

  func testLongLinesExpandTheDefaultButRespectManualAdjustment() {
    let text = "明日はいい天気になるといいですね。\nI hope that tomorrow will turn out to be a beautiful day."
    let size = CGSize(width: 335, height: 188)
    let placement = SubtitlePlacement()
    let adjusting = SubtitleTextLayout(text: text, fontSize: 30, placement: placement, area: size, adjusting: true)
    XCTAssertEqual(adjusting.frame, placement.frame(in: size))
    let fitted = SubtitleTextLayout(text: text, fontSize: 30, placement: placement, area: size, adjusting: false)
    XCTAssertGreaterThan(fitted.frame.height, adjusting.frame.height)
    XCTAssertLessThanOrEqual(fitted.measuredHeight, fitted.frame.height)
  }

  func testFullscreenDirectionDefaultsToVideoAndPreservesExplicitPreferences() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    XCTAssertEqual(ScreenDirection.saved(in: defaults), .video)
    defaults.set(true, forKey: "autoRotateFullscreen")
    XCTAssertEqual(ScreenDirection.saved(in: defaults), .video)
    defaults.set(false, forKey: "autoRotateFullscreen")
    XCTAssertEqual(ScreenDirection.saved(in: defaults), .system)
    for choice in ScreenDirection.allCases {
      defaults.set(choice.rawValue, forKey: "fullscreenDirection")
      XCTAssertEqual(ScreenDirection.saved(in: defaults), choice)
    }
    XCTAssertEqual(ScreenDirection.rotated(from: .portrait), .landscape)
    XCTAssertEqual(ScreenDirection.rotated(from: .landscapeRight), .portrait)
    XCTAssertNil(ScreenDirection.rotated(from: .unknown))
  }

  @MainActor
  func testDirectFullscreenWaitsForWindowAndCancelsPendingRotationOnExit() {
    let playback = PlaybackOrientation()
    let video = CGSize(width: 1920, height: 1080)
    playback.enterFullscreen(defaultDirection: .video, video: .zero)
    XCTAssertEqual(playback.pending, .video)
    playback.applyPending(video: video)
    XCTAssertEqual(playback.pending, .video)
    playback.leave(restore: true)
    XCTAssertNil(playback.pending)
    playback.enterFullscreen(defaultDirection: .portrait, video: .zero)
    XCTAssertEqual(playback.pending, .portrait)
    playback.leave(restore: false)
    playback.enterFullscreen(defaultDirection: .system, video: video)
    XCTAssertNil(playback.pending)
  }

  func testExplicitOrientationOverridesTheMovieAspect() {
    let video = CGSize(width: 1920, height: 1080)
    XCTAssertNil(ScreenDirection.system.mask(for: video))
    XCTAssertEqual(ScreenDirection.video.mask(for: video), .landscape)
    XCTAssertEqual(ScreenDirection.portrait.mask(for: video), .portrait)
    XCTAssertEqual(ScreenDirection.landscape.mask(for: .zero), .landscape)
  }

  func testSquareAndUnknownVideosNeverForceRotation() {
    XCTAssertNil(VideoOrientation.preferred(for: .zero))
    XCTAssertNil(VideoOrientation.preferred(for: CGSize(width: 500, height: 490)))
    XCTAssertEqual(VideoOrientation.preferred(for: CGSize(width: 1080, height: 1920)), .portrait)
    XCTAssertEqual(VideoOrientation.preferred(for: CGSize(width: 1920, height: 1080)), .landscape)
    XCTAssertEqual(VideoOrientation.mask(.landscapeLeft), .landscapeLeft)
    XCTAssertEqual(VideoOrientation.mask(.portraitUpsideDown), .portraitUpsideDown)
    XCTAssertNil(VideoOrientation.mask(.unknown))
  }

  func testResizeGripFollowsFingerAtTopRightEdge() {
    let area = CGSize(width: 360, height: 240)
    let placement = SubtitlePlacement(x: 1, y: 0, width: 0.8, height: 0.7)
    let before = placement.frame(in: area)
    let after = placement.resized(by: CGSize(width: -64, height: 32), in: area).frame(in: area)
    XCTAssertEqual(after.minX, before.minX, accuracy: 0.01)
    XCTAssertEqual(after.maxY, before.maxY, accuracy: 0.01)
    XCTAssertEqual(after.maxX, before.maxX - 64, accuracy: 0.01)
    XCTAssertEqual(after.minY, before.minY + 32, accuracy: 0.01)
  }
}
