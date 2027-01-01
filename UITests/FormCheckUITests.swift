import XCTest

/// One short walk through the main path on invented clips; everything is found by its identifier.
final class FormCheckUITests: XCTestCase {
    private func start(_ more: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-uiTesting"] + more
        app.launch()
        return app
    }
    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func testAClipCanBeDrawnOnAndPutBeside() {
        let app = start("-open", "clip")
        XCTAssertTrue(any(app, "clip-lines").waitForExistence(timeout: 90), "the clip page with its video")
        any(app, "clip-lines").tap()
        XCTAssertTrue(any(app, "mark-tool-line").waitForExistence(timeout: 10), "Lines opens the drawing tools")
        any(app, "clip-lines-done").tap()
        XCTAssertTrue(any(app, "clip-beside").waitForExistence(timeout: 10), "Done brings the other buttons back")
        any(app, "clip-beside").tap()
        XCTAssertTrue(any(app, "beside-figure").waitForExistence(timeout: 60), "the beside page")
    }
    func testARowFilmsAgainByItself() {
        let app = start("-sheet", "film")
        XCTAssertTrue(any(app, "film-mode-row").waitForExistence(timeout: 60), "the film page")
        any(app, "film-mode-row").tap()
        any(app, "film-start").tap()
        // Ten takes without a touch (a second lasts a tenth here), then the row ends by itself.
        XCTAssertTrue(any(app, "film-row-done").waitForExistence(timeout: 110), "ten takes, one after the other")
        XCTAssertTrue(any(app, "film-row-done").label.contains("10"), any(app, "film-row-done").label)
    }
    func testTheFourStillsStandBesideLastTime() {
        let app = start("-open", "stills")
        XCTAssertTrue(any(app, "still-b-top").waitForExistence(timeout: 60), "last time stands beside it")
        XCTAssertTrue(any(app, "stills-later").waitForExistence(timeout: 30))
        any(app, "stills-later").tap()
    }
    func testTheOtherPersonsClipIsOnlyLookedAt() {
        let app = start("-open", "guest")
        XCTAssertTrue(any(app, "clip-guest").waitForExistence(timeout: 90), "the clip says that it is shared")
        XCTAssertFalse(any(app, "clip-cut").exists)
        XCTAssertFalse(any(app, "clip-details").exists)
    }
    func testAFilmBecomesAClip() {
        let app = start("-sheet", "film")
        XCTAssertTrue(any(app, "film-start").waitForExistence(timeout: 60), "the film page")
        any(app, "film-start").tap()
        XCTAssertTrue(any(app, "film-look").waitForExistence(timeout: 60), "after the countdown and the take it is saved")
    }
}

extension FormCheckUITests {
    /// The model clip is found by typing in the list, and then stands beside.
    func testFindingTheClipBeside() {
        let app = XCUIApplication(); app.launchArguments = ["-demo", "-uiTesting", "-open", "clip"]; app.launch()
        let q = { (id: String) in app.descendants(matching: .any)[id].firstMatch }
        XCTAssertTrue(q("clip-beside").waitForExistence(timeout: 90)); q("clip-beside").tap()
        XCTAssertTrue(q("beside-pick").waitForExistence(timeout: 60)); q("beside-pick").tap()
        let search = q("beside-pick-search")
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        let all = XCTAttachment(screenshot: app.screenshot()); all.name = "clip-list"; all.lifetime = .keepAlways; add(all)
        search.typeText("model")
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "beside-pick-row-"))
        XCTAssertEqual(rows.count, 1)
        rows.firstMatch.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 10))
        XCTAssertTrue(q("beside-model").isSelected)
    }

    #if os(iOS)
    /// Film: the movement is found by typing, and the camera page opens once the list is gone.
    func testFindingTheMovementToFilm() {
        let app = XCUIApplication(); app.launchArguments = ["-demo", "-uiTesting"]; app.launch()
        let q = { (id: String) in app.descendants(matching: .any)[id].firstMatch }
        XCTAssertTrue(q("home-film").waitForExistence(timeout: 60))
        for _ in 0..<6 where !q("home-film").isHittable { app.swipeUp(velocity: .slow) }
        q("home-film").tap()
        let search = q("home-film-search")
        XCTAssertTrue(search.waitForExistence(timeout: 10)); search.typeText("driv")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "home-film-row-")).firstMatch.tap()
        XCTAssertTrue(q("film-mode-row").waitForExistence(timeout: 60), "the film page")
    }
    #endif
}
