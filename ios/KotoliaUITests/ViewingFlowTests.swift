import XCTest

@MainActor
final class ViewingFlowTests: XCTestCase {
  private let app = XCUIApplication()

  private func start(language: String = "zh-Hans", dark: Bool = false, movie: String? = nil,
                     arguments: [String] = []) {
    continueAfterFailure = false
    app.launchArguments = [
      "-viewingTest", "-AppleLanguages", "(\(language))", "-appLanguage", language,
      "-theme", dark ? "dark" : "light", "-autoTranslate", movie == nil ? "YES" : "NO",
      "-subtitleMode", "bilingual", "-target", "zh-CN"
    ] + arguments
    app.launchEnvironment["KOTOLIA_TEST_MOVIE"] = movie
    app.launch()
  }

  private func item(_ id: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: id).firstMatch
  }

  private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(element.waitForExistence(timeout: 8), file: file, line: line)
    element.tap()
  }

  private func save(_ title: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = title
    shot.lifetime = .keepAlways
    add(shot)
  }

  func testEmptyLibraryWithFolders() {
    start(language: "en")
    let open = item("library.openVideo")
    XCTAssertTrue(open.waitForExistence(timeout: 8))
    tap(item("library.add"))
    tap(app.buttons["New folder"].firstMatch)
    let field = app.alerts.textFields.firstMatch
    tap(field)
    field.typeText("Test")
    tap(app.alerts.buttons["Save"].firstMatch)
    let all = item("library.filter.all")
    XCTAssertTrue(all.waitForExistence(timeout: 5))
    XCTAssertTrue(open.isHittable)
    XCTAssertFalse(item("library.search").exists)
    XCTAssertEqual(open.frame.midX, app.frame.midX, accuracy: 4)
    XCTAssertGreaterThan(open.frame.midY, app.frame.midY)
    save("library-empty-with-folder")
    for filter in [item("library.filter.favorites"), item("library.filter.unfiled"), app.buttons["Test"].firstMatch] {
      tap(filter)
      let showAll = item("library.showAll")
      XCTAssertTrue(showAll.waitForExistence(timeout: 5))
      XCTAssertEqual(showAll.frame.midX, app.frame.midX, accuracy: 4)
      tap(showAll)
      XCTAssertTrue(open.waitForExistence(timeout: 5))
    }
  }

  func testLibrarySpotlightAndCatalog() async throws {
    start(language: "en", movie: try await TestMovie.make())
    let cover = item("library.featuredCover")
    XCTAssertTrue(cover.waitForExistence(timeout: 8))
    XCTAssertFalse(app.sliders.firstMatch.exists)
    XCTAssertFalse(app.buttons["Play"].firstMatch.exists)
    XCTAssertTrue(item("library.shelfCover").exists)
    tap(item("library.sort"))
    tap(app.buttons["By title"].firstMatch)
    tap(item("library.scope"))
    tap(app.buttons["Favorites"].firstMatch)
    XCTAssertTrue(app.staticTexts["No favorites yet"].waitForExistence(timeout: 5))
    tap(app.buttons["View all videos"].firstMatch)
    XCTAssertTrue(item("library.shelfCover").waitForExistence(timeout: 5))
    tap(item("library.catalog"))
    tap(item("library.filter.favorites"))
    XCTAssertTrue(item("library.showAll").waitForExistence(timeout: 5))
    tap(item("library.home"))
    tap(cover)
    XCTAssertTrue(item("subtitles.current").waitForExistence(timeout: 8))
  }

  func testShelfCoverOpensCaptionedPlayer() async throws {
    start(language: "en", movie: try await TestMovie.make())
    tap(item("library.shelfCover"))
    XCTAssertTrue(item("subtitles.current").waitForExistence(timeout: 8))
    XCTAssertTrue(item("player.playPause").isHittable)
    XCTAssertFalse(item("library.featuredCover").exists)
  }

  func testTopLevelModels() {
    start()
    XCTAssertTrue(item("library.openVideo").waitForExistence(timeout: 8))
    save("library-empty")
    tap(app.buttons["设置"].firstMatch)
    XCTAssertTrue(item("settings.appearance").waitForExistence(timeout: 5))
    XCTAssertTrue(item("settings.subtitles").exists)
    save("settings")
    tap(item("settings.models"))
    XCTAssertTrue(item("resources.installed").waitForExistence(timeout: 5))
    XCTAssertFalse(item("modelPackPicker").exists)
    XCTAssertTrue(item("resources.translators").exists)
    XCTAssertFalse(item("resources.provider").exists)
    XCTAssertFalse(app.staticTexts["Qwen3.5 4B"].exists)
    save("models")
    tap(item("resources.translators"))
    XCTAssertTrue(item("resources.provider").waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Tencent Hy-MT3 1.8B"].exists)
    XCTAssertTrue(app.staticTexts["Qwen3.5 0.8B"].exists)
    XCTAssertTrue(app.staticTexts["Qwen3.5 2B"].exists)
    XCTAssertTrue(app.staticTexts["Qwen3.5 4B"].exists)
    save("translation-models")
    app.navigationBars.buttons.element(boundBy: 0).tap()
    tap(item("resources.advanced"))
    XCTAssertTrue(item("promptCacheLimit").waitForExistence(timeout: 5))
    XCTAssertFalse(item("modelPackPicker").exists)
    save("models-advanced")
  }

  func testSubtitlesShortcut() {
    start(language: "ja", dark: true)
    tap(app.buttons["設定"].firstMatch)
    tap(item("settings.subtitles"))
    XCTAssertTrue(item("overlap.default").waitForExistence(timeout: 5))
    XCTAssertFalse(item("subtitles.speakers").exists)
    save("subtitle-settings-ja")
    tap(item("subtitles.resources"))
    XCTAssertTrue(item("resources.installed").waitForExistence(timeout: 5))
    save("shortcut-ja")
  }

  func testExploreAddress() {
    start(language: "en", dark: true)
    tap(app.buttons["Explore"].firstMatch)
    let field = app.textFields["browser.address"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    save("explore-en")
    tap(field)
    field.typeText("https:///")
    tap(item("browser.go"))
    XCTAssertTrue(field.exists)
    save("invalid-address-en")
  }

  func testDirectFullscreenRotationOnlyLastsUntilExit() async throws {
    start(language: "en", movie: try await TestMovie.make(),
          arguments: ["-movieWithoutSubtitles", "-fullscreenDirection", "video"])
    let cover = item("library.featuredCover")
    let rotate = item("player.orientation")
    tap(cover)
    XCTAssertTrue(rotate.waitForExistence(timeout: 8))
    tap(item("player.playPause"))
    func waitForLandscape(_ landscape: Bool) {
      let expected = NSPredicate { [self] _, _ in
        (self.app.frame.width > self.app.frame.height) == landscape
      }
      let ready = XCTNSPredicateExpectation(predicate: expected, object: app)
      XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 6), .completed)
    }
    waitForLandscape(true)
    tap(rotate)
    waitForLandscape(false)
    tap(item("player.fullscreen"))
    tap(cover)
    XCTAssertTrue(rotate.waitForExistence(timeout: 8))
    waitForLandscape(true)
  }

  func testUncaptionedMovieStartsFullscreenWithoutGeneration() async throws {
    start(language: "en", movie: try await TestMovie.make(),
          arguments: ["-movieWithoutSubtitles", "-autoPlayback", "YES"])
    tap(item("library.featuredCover"))
    let full = item("player.fullscreen")
    XCTAssertTrue(full.waitForExistence(timeout: 8))
    XCTAssertEqual(full.label, "Back")
    tap(item("player.playPause"))
    XCTAssertFalse(item("subtitles.generate").exists)
    XCTAssertFalse(app.alerts.firstMatch.exists)
    let cc = item("player.captions")
    XCTAssertEqual(cc.label, "Create subtitles")
    tap(cc)
    let prompt = app.alerts.firstMatch
    XCTAssertTrue(prompt.waitForExistence(timeout: 5))
    XCTAssertTrue(prompt.buttons["Import SRT"].exists)
    XCTAssertTrue(prompt.buttons["Download and start"].exists || prompt.buttons["Start"].exists)
    tap(prompt.buttons["Cancel"])
    XCTAssertEqual(cc.label, "Create subtitles")
    XCTAssertFalse(item("subtitles.generate").exists)
    tap(full)
    XCTAssertTrue(item("library.featuredCover").waitForExistence(timeout: 5))
    XCTAssertFalse(item("player.surface").exists)
  }

  func testPlaybackHistoryList() {
    start(language: "en")
    tap(app.buttons["Explore"].firstMatch)
    tap(app.buttons["Playback history"].firstMatch)
    XCTAssertTrue(app.staticTexts["No playback history"].firstMatch.waitForExistence(timeout: 5))
    save("playback-history")
  }

  func testCaptionMenu() async throws {
    start(movie: try await TestMovie.make())
    let harbor = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Harbor")).firstMatch
    tap(harbor)
    XCTAssertTrue(item("subtitles.current").waitForExistence(timeout: 8))
    save("player")
    if item("player.playPause").exists { item("player.playPause").tap() }
    // Search pins the test row while the picture and playhead continue.
    let search = app.textFields["subtitles.search"].firstMatch
    tap(search)
    search.typeText("55\n")
    let menu = item("subtitles.rowMenu.55")
    tap(menu)
    XCTAssertTrue(app.buttons["重新翻译这一句"].firstMatch.waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["重新生成这一句"].firstMatch.exists)
    save("cue-actions")
    tap(app.buttons["重新生成这一句"].firstMatch)
    XCTAssertTrue(app.buttons["取消"].firstMatch.waitForExistence(timeout: 4))
    XCTAssertFalse(item("overlap.once").exists)
    tap(app.buttons["取消"].firstMatch)
    tap(menu)
    tap(app.buttons["清除此句译文"].firstMatch)
    tap(app.alerts.buttons["清除"].firstMatch)
    tap(menu)
    tap(app.buttons["撤销译文修改"].firstMatch)
    tap(item("subtitles.current"))
    XCTAssertTrue(item("subtitles.restoreSearch").waitForExistence(timeout: 3))
    XCTAssertTrue(item("subtitles.more").exists)
  }

  func testInlineControlsAndDownloads() async throws {
    let page = try LoopbackPage()
    defer { page.stop() }
    let address = try await page.start()
    start(language: "en")
    tap(app.buttons["Explore"].firstMatch)
    let field = app.textFields["browser.address"].firstMatch
    tap(field)
    field.typeText(address + "\n")
    let web = app.webViews.firstMatch
    XCTAssertTrue(web.buttons["Download"].firstMatch.waitForExistence(timeout: 25))
    let action = web.switches["Show subtitles"].firstMatch
    XCTAssertTrue(action.waitForExistence(timeout: 4))
    let play = web.buttons["Play or pause"].firstMatch
    XCTAssertTrue(play.exists)
    tap(item("browser.tabs"))
    XCTAssertTrue(app.buttons["Close tab"].firstMatch.waitForExistence(timeout: 5))
    tap(app.buttons["Done"].firstMatch)
    tap(item("browser.more"))
    tap(app.buttons["Downloads"].firstMatch)
    tap(app.buttons["Done"].firstMatch)
    XCTAssertTrue(action.waitForExistence(timeout: 6))
    tap(action)
    XCTAssertTrue(web.switches["Hide subtitles"].firstMatch.waitForExistence(timeout: 4))
    XCTAssertTrue(web.exists)
    XCTAssertFalse(item("subtitles.more").exists)
    tap(web.buttons["More"].firstMatch)
    XCTAssertTrue(item("player.ratio").waitForExistence(timeout: 4))
    tap(item("player.closeDrawer"))
    XCTAssertTrue(web.exists)
    tap(web.buttons["Full screen"].firstMatch)
    XCTAssertTrue(web.buttons["Exit full screen"].firstMatch.waitForExistence(timeout: 6))
    XCTAssertTrue(web.buttons["Playback speed"].firstMatch.exists)
    tap(web.buttons["Exit full screen"].firstMatch)
    XCTAssertTrue(item("browser.tabs").waitForExistence(timeout: 6))
    XCTAssertFalse(app.alerts.firstMatch.exists)
    tap(web.buttons["More"].firstMatch)
    XCTAssertTrue(app.buttons["Generate while watching"].firstMatch.waitForExistence(timeout: 5))
    tap(item("player.closeDrawer"))
    XCTAssertTrue(web.exists)
    XCTAssertFalse(item("subtitles.more").exists)
  }

  func testSearchEngineSheet() {
    start(language: "en")
    tap(app.buttons["Settings"].firstMatch)
    tap(item("settings.browser"))
    XCTAssertTrue(app.switches["Show tabs in Explore"].firstMatch.waitForExistence(timeout: 6))
    tap(item("settings.engine"))
    XCTAssertTrue(app.buttons["Yandex"].firstMatch.waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["DuckDuckGo"].firstMatch.exists)
    tap(app.buttons["Cancel"].firstMatch)
    XCTAssertTrue(item("settings.engine").waitForExistence(timeout: 5))
  }

  func testUserscriptSettings() {
    start(language: "en")
    tap(app.buttons["Settings"].firstMatch)
    tap(item("settings.browser"))
    tap(app.buttons["Userscripts"].firstMatch)
    tap(app.buttons["New script"].firstMatch)
    XCTAssertTrue(app.textViews["JavaScript code"].firstMatch.waitForExistence(timeout: 5))
    save("userscript-editor")
  }

  func testDiscoveredSubtitleResource() async throws {
    let page = try LoopbackPage()
    defer { page.stop() }
    let address = try await page.start()
    start(language: "en")
    tap(app.buttons["Explore"].firstMatch)
    let field = app.textFields["browser.address"].firstMatch
    tap(field)
    field.typeText(address + "\n")
    XCTAssertTrue(app.buttons["Download"].firstMatch.waitForExistence(timeout: 10))
    tap(item("browser.videos"))
    let track = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "fixture.vtt")).firstMatch
    XCTAssertTrue(app.staticTexts["Current video"].firstMatch.waitForExistence(timeout: 8))
    XCTAssertFalse(track.exists)
    XCTAssertFalse(app.buttons["Playback tools"].firstMatch.exists)
    XCTAssertTrue(app.buttons["Download video"].firstMatch.exists)
    XCTAssertTrue(app.buttons["Open player"].firstMatch.exists)
    tap(item("browser.allResources"))
    XCTAssertTrue(track.waitForExistence(timeout: 8))
    XCTAssertTrue(track.label.contains("Fixture captions"))
    XCTAssertTrue(app.buttons["Copy link"].firstMatch.exists)
    save("detected-resources")
  }

  func testFirstPageNavigation() async throws {
    let page = try LoopbackPage()
    defer { page.stop() }
    let address = try await page.start()
    start(language: "en")
    for destination in ["", "Explore", "Settings", "Library"] {
      tap(app.buttons["Explore"].firstMatch)
      let field = app.textFields["browser.address"].firstMatch
      tap(field)
      field.typeText(address + "\n")
      let web = app.webViews.firstMatch
      XCTAssertTrue(web.waitForExistence(timeout: 10))
      XCTAssertTrue(web.staticTexts["Field notes"].firstMatch.waitForExistence(timeout: 25))
      if destination.isEmpty {
        web.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).press(forDuration: 0.05,
          thenDragTo: web.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)))
        XCTAssertTrue(field.waitForExistence(timeout: 6))
      } else {
        tap(item("browser.more"))
        if destination == "Explore" {
          XCTAssertFalse(app.buttons["New tab"].firstMatch.exists)
          for label in ["Find on page", "Share page", "Copy link", "Reload"] {
            let action = app.buttons[label].firstMatch
            XCTAssertTrue(action.waitForExistence(timeout: 5), label)
            XCTAssertTrue(action.isHittable, label)
          }
          XCTAssertFalse(app.buttons["Browser settings"].firstMatch.exists)
          save("browser-menu")
        }
        let button = app.buttons[destination].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 6))
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let tab = app.tabBars.buttons[destination].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 6))
        XCTAssertTrue(tab.isSelected)
        if destination == "Explore" { XCTAssertTrue(field.waitForExistence(timeout: 6)) }
      }
    }
  }

  private func toggleAdBlocking(capture: Bool = false) {
    tap(item("browser.more"))
    let find = app.buttons["Find on page"].firstMatch
    XCTAssertTrue(find.waitForExistence(timeout: 5))
    let ads = app.buttons["Ad Blocking"].firstMatch
    if capture { save("menu-before-scroll") }
    // Scroll inside the menu, leaving the web page at its original position.
    find.swipeUp()
    let visible = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: ads)
    wait(for: [visible], timeout: 5)
    XCTAssertTrue(app.buttons["Kotolia Player"].firstMatch.isHittable)
    if capture { save("menu-after-scroll") }
    ads.tap()
  }

  private func checkPinch(_ surface: XCUIElement, menu: XCUIElement) {
    surface.pinch(withScale: 2, velocity: 1.5)
    save("pinch-feedback")
    tap(menu)
    let reset = item("player.resetZoom")
    XCTAssertTrue(reset.waitForExistence(timeout: 5))
    XCTAssertTrue(reset.isEnabled)
    save("pinch-settings")
    tap(reset)
    XCTAssertFalse(reset.isEnabled)
  }

  func testLibraryPinchAndReset() async throws {
    start(language: "en", movie: try await TestMovie.make(),
          arguments: ["-movieWithoutSubtitles", "-fullscreenDirection", "system"])
    tap(item("library.featuredCover"))
    tap(item("player.playPause"))
    checkPinch(item("player.surface"), menu: item("player.more"))
  }

  func testInlineButtonsMoveWithZoomedPage() async throws {
    let page = try LoopbackPage()
    defer { page.stop() }
    // Keep the reference element fully visible after the horizontal pan.
    let address = try await page.start(centerMarker: true)
    start(language: "en", arguments: ["-inlinePlayer", "YES"])
    tap(app.buttons["Explore"].firstMatch)
    let field = app.textFields["browser.address"].firstMatch
    tap(field)
    field.typeText(address + "\n")
    let web = app.webViews.firstMatch
    let marker = web.buttons["Skip ad"].firstMatch
    let play = web.buttons["Play or pause"].firstMatch
    XCTAssertTrue(play.waitForExistence(timeout: 15))
    let original = play.frame
    let anchor = marker.frame
    web.pinch(withScale: 1.45, velocity: 1)
    let from = web.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.64))
    from.press(forDuration: 0.12, thenDragTo: from.withOffset(CGVector(dx: -44, dy: -24)),
               withVelocity: .slow, thenHoldForDuration: 0.3)
    let zoomed = play.frame
    let moved = marker.frame
    let scale = moved.width / anchor.width
    save("inline-zoom-pan")
    XCTAssertGreaterThan(scale, 1.1)
    XCTAssertEqual(zoomed.width, original.width * scale, accuracy: 4)
    XCTAssertEqual(zoomed.midX - moved.midX, (original.midX - anchor.midX) * scale, accuracy: 5)
    XCTAssertEqual(zoomed.midY - moved.midY, (original.midY - anchor.midY) * scale, accuracy: 5)
  }

  func testWebPinchAndReset() async throws {
    let page = try LoopbackPage()
    defer { page.stop() }
    let address = try await page.start()
    start(language: "en", arguments: ["-fullscreenDirection", "system", "-inlinePlayer", "YES"])
    tap(app.buttons["Explore"].firstMatch)
    let field = app.textFields["browser.address"].firstMatch
    tap(field)
    field.typeText(address + "\n")
    let web = app.webViews.firstMatch
    tap(web.buttons["Full screen"].firstMatch)
    XCTAssertTrue(web.buttons["Rotate screen"].firstMatch.waitForExistence(timeout: 5))
    checkPinch(web, menu: web.buttons["More"].firstMatch)
  }

  func testBrowserBarFollowsScroll() async throws {
    let page = try LoopbackPage()
    defer { page.stop() }
    let address = try await page.start()
    start(language: "en")
    tap(app.buttons["Explore"].firstMatch)
    let field = app.textFields["browser.address"].firstMatch
    tap(field)
    field.typeText(address + "\n")
    let web = app.webViews.firstMatch
    XCTAssertTrue(web.waitForExistence(timeout: 10))
    XCTAssertTrue(web.staticTexts["Field notes"].firstMatch.waitForExistence(timeout: 25))
    let download = app.buttons["Download"].firstMatch
    XCTAssertTrue(download.waitForExistence(timeout: 6))
    XCTAssertGreaterThan(download.frame.midX, app.frame.midX)
    XCTAssertTrue(web.switches["Show subtitles"].firstMatch.waitForExistence(timeout: 5))
    save("browser")
    XCTAssertTrue(web.buttons["Skip ad"].firstMatch.exists)
    toggleAdBlocking(capture: true)
    XCTAssertTrue(web.buttons["Skipped"].firstMatch.waitForExistence(timeout: 6))
    XCTAssertFalse(web.staticTexts["Advertisement"].firstMatch.exists)
    toggleAdBlocking()
    XCTAssertTrue(web.staticTexts["Advertisement"].firstMatch.waitForExistence(timeout: 6))
    web.swipeUp()
    XCTAssertTrue(item("browser.expand").waitForExistence(timeout: 6))
    XCTAssertFalse(item("browser.more").exists)
    save("browser-small")
    web.swipeDown()
    XCTAssertTrue(item("browser.edit").waitForExistence(timeout: 6))
    tap(item("browser.close"))
    XCTAssertTrue(field.waitForExistence(timeout: 6))
  }

  private func openProvider() {
    tap(app.buttons["Settings"].firstMatch)
    tap(item("settings.models"))
    tap(item("resources.translators"))
    tap(item("resources.provider"))
    XCTAssertTrue(item("cloud.apiKey").waitForExistence(timeout: 5))
  }

  func testCloudRequiresConsent() {
    start(language: "en", dark: true, arguments: ["-mockCloud"])
    openProvider()
    XCTAssertFalse(item("cloud.save").isEnabled)
    XCTAssertFalse(item("cloud.test").isEnabled)
    save("provider")
    tap(item("cloud.options"))
    XCTAssertTrue(item("cloud.concurrency").waitForExistence(timeout: 6))
    XCTAssertFalse(item("cloud.context").exists)
    XCTAssertFalse(item("cloud.prompt").exists)
    for id in ["cloud.retries", "cloud.thinking", "cloud.extra"] {
      XCTAssertTrue(item(id).exists, id)
    }
    save("provider-options")
  }

  func testMockTranslationResumeAndFinish() async throws {
    start(language: "en", movie: try await TestMovie.make(), arguments: ["-mockCloud", "-untranslatedMovie"])
    openProvider()
    let key = app.secureTextFields["cloud.apiKey"].firstMatch
    tap(key)
    key.typeText("fixture")
    tap(item("cloud.save"))
    XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 4))
    save("provider-consent")
    tap(app.alerts.buttons["Confirm"].firstMatch)
    XCTAssertTrue(item("cloud.delete").waitForExistence(timeout: 6))
    tap(app.buttons["Library"].firstMatch)
    tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Harbor")).firstMatch)
    XCTAssertTrue(item("subtitles.translate").waitForExistence(timeout: 5))
    if item("player.playPause").exists { item("player.playPause").tap() }
    tap(item("subtitles.translate"))
    XCTAssertTrue(item("subtitles.progress").waitForExistence(timeout: 6))
    save("translation-progress")
    tap(item("subtitles.stop"))
    XCTAssertTrue(item("subtitles.translate").waitForExistence(timeout: 8))
    save("translation-paused")
    tap(item("subtitles.translate"))
    XCTAssertTrue(app.staticTexts["60 of 60 lines"].firstMatch.waitForExistence(timeout: 16))
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Mock translation")).firstMatch.exists)
    save("translation-complete")
  }

  func testCompatibleModelsDoNotEnableTranslation() {
    start(language: "en", arguments: ["-mockCloud"])
    openProvider()
    XCTAssertFalse(item("cloud.models").exists)
    tap(item("cloud.provider"))
    tap(app.buttons["OpenAI-compatible"].firstMatch)
    let address = app.textFields["cloud.endpoint"].firstMatch
    tap(address)
    address.typeText("https://service.invalid/v1")
    let key = app.secureTextFields["cloud.apiKey"].firstMatch
    tap(key)
    key.typeText("fixture")
    tap(item("cloud.models"))
    tap(app.alerts.buttons["Fetch models"].firstMatch)
    tap(item("cloud.modelChoice.0"))
    let chosen = app.textFields["cloud.model"].firstMatch
    XCTAssertTrue(chosen.waitForExistence(timeout: 6))
    XCTAssertEqual(chosen.value as? String, "fixture-chat")
    XCTAssertFalse(item("cloud.delete").exists)
    XCTAssertTrue(item("cloud.save").isEnabled)
  }

  func testPlayerControlsAndPlacement() async throws {
    start(language: "en", movie: try await TestMovie.make())
    tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Harbor")).firstMatch)
    let surface = item("player.surface")
    XCTAssertTrue(surface.waitForExistence(timeout: 8))
    let pause = item("player.playPause")
    if !pause.exists {
      surface.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.3)).tap()
    }
    tap(pause)
    XCTAssertTrue(item("player.timeline").waitForExistence(timeout: 5))
    let cc = item("player.captions")
    XCTAssertEqual(cc.label, "Hide subtitles")
    tap(cc)
    XCTAssertEqual(cc.label, "Show subtitles")
    tap(cc)
    XCTAssertEqual(cc.label, "Hide subtitles")
    XCTAssertFalse(app.alerts.firstMatch.exists)
    let start = surface.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.32))
    let end = surface.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.32))
    let timeline = item("player.timeline")
    timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
    let jumped = NSPredicate(format: "value BEGINSWITH '00:4'")
    let moved = XCTNSPredicateExpectation(predicate: jumped, object: timeline)
    await fulfillment(of: [moved], timeout: 5)
    XCTAssertEqual(pause.label, "Play")
    let previous = timeline.value as? String
    start.press(forDuration: 0.05, thenDragTo: end)
    XCTAssertNotEqual(item("player.timeline").value as? String, previous)
    tap(item("player.fullscreen"))
    XCTAssertTrue(item("player.more").waitForExistence(timeout: 6))
    save("fullscreen")
    if item("player.lockRotation").exists {
      tap(item("player.lockRotation"))
      tap(item("player.lockRotation"))
    }
    tap(item("player.more"))
    XCTAssertTrue(item("player.speed").waitForExistence(timeout: 5))
    XCTAssertTrue(item("player.holdSpeed").exists)
    save("drawer")
    tap(item("player.speed"))
    tap(app.buttons["1.5×"].firstMatch)
    XCTAssertTrue(item("player.ratio").waitForExistence(timeout: 4))
    tap(item("player.ratio"))
    tap(app.buttons["4:3"].firstMatch)
    let zoom = app.sliders["player.zoom"].firstMatch
    XCTAssertTrue(zoom.waitForExistence(timeout: 5))
    zoom.adjust(toNormalizedSliderPosition: 0.55)
    tap(item("player.resetZoom"))
    let adjust = item("player.adjustBox")
    if !adjust.isHittable { item("player.ratio").swipeUp() }
    tap(adjust)
    let box = item("player.box")
    XCTAssertTrue(box.waitForExistence(timeout: 4))
    let before = box.frame
    let center = box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    center.press(forDuration: 0.15, thenDragTo: center.withOffset(CGVector(dx: 0, dy: -45)))
    XCTAssertLessThan(box.frame.midY, before.midY - 8)
    let resize = item("player.resizeBox")
    XCTAssertTrue(resize.exists)
    let grip = resize.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    grip.press(forDuration: 0.15, thenDragTo: grip.withOffset(CGVector(dx: -65, dy: -24)))
    XCTAssertLessThan(box.frame.width, before.width - 10)
    save("subtitle-adjustment")
    tap(item("player.resetBox"))
    XCTAssertEqual(box.frame.midY, before.midY, accuracy: 3)
    tap(item("player.lockBox"))
    XCTAssertFalse(resize.exists)
    tap(item("player.fullscreen"))
    XCTAssertTrue(item("subtitles.current").waitForExistence(timeout: 8))
  }

  func testOverlappingCaptionsAtLargeSize() async throws {
    start(movie: try await TestMovie.make(), arguments: ["-overlapTest", "-font", "30"])
    tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Harbor")).firstMatch)
    XCTAssertTrue(item("player.surface").waitForExistence(timeout: 8))
    if item("player.playPause").exists { item("player.playPause").tap() }
    XCTAssertTrue(item("subtitles.row.1").waitForExistence(timeout: 8))
    XCTAssertTrue(item("subtitles.row.2").exists)
    save("two-captions")
  }
}
