import XCTest

@MainActor
final class DeletePagesTest: XCTestCase {
    func testDeleteAllPages() {
        let app = XCUIApplication()
        // Any key will do: without one the app only shows how to pair.
        app.launchEnvironment["CLAUDE_DRAW_KEY"] = Data(count: 32).base64EncodedString()
        app.launch()
        let newPage = app.buttons["New page"]
        XCTAssertTrue(newPage.waitForExistence(timeout: 10))
        newPage.tap()
        newPage.tap()
        XCTAssertFalse(app.staticTexts["1 / 1"].exists)
        app.buttons["Delete"].tap()
        app.buttons["Delete all pages"].tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Yes, delete all'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
        confirm.tap()
        XCTAssertTrue(app.staticTexts["1 / 1"].waitForExistence(timeout: 5))
    }
}
