import XCTest

// The main path on invented data (`-demo`). Things are found by their identifier.
final class FormCheckUITests: XCTestCase {
    private func start(_ extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-uiTesting"] + extra
        app.launch()
        return app
    }

    func testOpenAMovement() {
        let app = start()
        XCTAssertTrue(app.buttons["home-movement-mv_driver"].waitForExistence(timeout: 10))
    }
}
