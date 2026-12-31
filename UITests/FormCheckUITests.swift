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
    func testAFilmBecomesAClip() {
        let app = start("-sheet", "film")
        XCTAssertTrue(any(app, "film-start").waitForExistence(timeout: 60), "the film page")
        any(app, "film-start").tap()
        XCTAssertTrue(any(app, "film-look").waitForExistence(timeout: 60), "after the countdown and the take it is saved")
    }
}
