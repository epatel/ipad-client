import XCTest

@MainActor
final class TemplateTest: XCTestCase {
    func testChooseATemplate() {
        let app = XCUIApplication()
        // Any key will do: without one the app only shows how to pair.
        app.launchEnvironment["CLAUDE_DRAW_KEY"] = Data(count: 32).base64EncodedString()
        app.launch()
        let menu = app.buttons["Template"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        app.buttons["New page"].tap()
        menu.tap()
        let browser = app.buttons["Browser"]
        XCTAssertTrue(browser.waitForExistence(timeout: 5))
        keep("menu")
        browser.tap()
        XCTAssertTrue(browser.waitForNonExistence(timeout: 5))
        keep("browser template")
        menu.tap()
        XCTAssertTrue(browser.waitForExistence(timeout: 5))
        XCTAssertTrue(browser.isSelected)
        app.buttons["Blank"].tap()
    }

    private func keep(_ name: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
