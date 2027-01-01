import XCTest

/// The iPad half of mac/e2e.py, which starts the server and shows a page first.
@MainActor
final class ConversationTest: XCTestCase {
    func testAnswerAPageFromClaude() throws {
        let key = try XCTUnwrap(
            ProcessInfo.processInfo.environment["CLAUDE_DRAW_KEY"], "start this test with `make e2e`")
        let app = XCUIApplication()
        app.launchEnvironment["CLAUDE_DRAW_KEY"] = key
        app.launch()
        // In dark mode, because more can go wrong there: the picture for Claude must be light all the same.
        let dark = app.buttons["Dark mode"], light = app.buttons["Light mode"]
        if !dark.waitForExistence(timeout: 10) { light.tap() }  // still dark from a test that failed
        dark.tap()
        XCTAssertTrue(light.waitForExistence(timeout: 5))
        let status = app.staticTexts["status"]
        let connected = NSPredicate(format: "label IN {'Connected', 'Claude is waiting for you'}")
        wait(for: [expectation(for: connected, evaluatedWith: status)], timeout: 20)

        let paper = app.scrollViews["paper"]
        func at(_ x: Double, _ y: Double) -> XCUICoordinate {
            // In page units, which are 1000 to the width of the screen.
            let zoom = paper.frame.width / 1000
            return app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: x * zoom, dy: app.navigationBars.firstMatch.frame.maxY + y * zoom))
        }
        at(300, 145).tap()  // the first checkbox, by its label
        at(78, 200).press(forDuration: 0.05, thenDragTo: at(84, 206))  // the second, as the Pencil does
        at(200, 700).press(forDuration: 0.05, thenDragTo: at(800, 900))
        keep("before Send")
        app.buttons["Send"].tap()

        // Claude tells what it is doing.
        let step = app.staticTexts["Checking your answer"]
        XCTAssertTrue(step.waitForExistence(timeout: 15))
        step.tap()
        XCTAssertTrue(app.staticTexts["Looking at your page"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["rm -rf build"].waitForExistence(timeout: 3))
        XCTAssertEqual(status.label, "Claude needs you on the Mac")
        keep("progress")
        app.buttons["Close this notice"].tap()
        XCTAssertFalse(app.staticTexts["rm -rf build"].exists)

        // Now Claude draws on the page, and opens a web page.
        let hello = app.webViews.staticTexts["Hello from the Mac"]
        XCTAssertTrue(hello.waitForExistence(timeout: 15))
        keep("web page")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Hide Claude's marks"].waitForExistence(timeout: 5))
        keep("marks from Claude")
        app.buttons["Web page"].tap()
        XCTAssertTrue(hello.waitForExistence(timeout: 5))
        app.buttons["Capture"].tap()
        XCTAssertTrue(app.buttons["Send"].waitForExistence(timeout: 5))
        keep("capture")
        app.buttons["Send"].tap()
        // Claude opens the page again, which has changed.
        XCTAssertTrue(app.webViews.staticTexts["Visit 2"].waitForExistence(timeout: 15))
        // Safari reaches the Mac through the app, which is in the background then.
        app.buttons["Open in Safari"].tap()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.webViews.staticTexts["Hello from the Mac"].waitForExistence(timeout: 20))
        keep("Safari")
        app.activate()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        light.tap()
        XCTAssertTrue(dark.waitForExistence(timeout: 5))
        keep("light again")
        dark.press(forDuration: 1)
        app.buttons["Same as iPad"].tap()
        try sendPagesTogether(app, at)
        followTheBoard(app)
    }

    /// Claude shows three pages together, and the user sends two of them together.
    private func sendPagesTogether(_ app: XCUIApplication, _ at: (Double, Double) -> XCUICoordinate) throws {
        app.buttons["New page"].tap()
        let place = app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]+ / [0-9]+'")).firstMatch
        let last = try XCTUnwrap(Int(place.label.components(separatedBy: " / ")[1]))
        at(200, 700).press(forDuration: 0.05, thenDragTo: at(800, 900))
        app.buttons["Send"].tap()
        XCTAssertTrue(app.staticTexts["\(last + 1) / \(last + 3)"].waitForExistence(timeout: 15))
        at(200, 700).press(forDuration: 0.05, thenDragTo: at(800, 900))
        XCTAssertFalse(app.buttons["Back in group"].isEnabled)
        app.buttons["Forward in group"].tap()
        XCTAssertTrue(app.staticTexts["2 of 3"].waitForExistence(timeout: 5))
        app.buttons["Forward in group"].tap()
        at(200, 900).press(forDuration: 0.05, thenDragTo: at(800, 700))
        keep("page of a group")
        app.buttons["Send several pages"].tap()
        let sendTwo = app.buttons["Send 2"]
        XCTAssertTrue(sendTwo.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Page \(last + 3)"].isSelected)
        keep("send several")
        sendTwo.tap()
        XCTAssertTrue(app.buttons["Hide Claude's marks"].waitForExistence(timeout: 15))
    }

    /// Claude opens a board with a design, and changes the design after the user sends a capture of it.
    private func followTheBoard(_ app: XCUIApplication) {
        XCTAssertTrue(app.webViews.staticTexts["Log in here"].waitForExistence(timeout: 20))
        keep("board")
        let web = app.webViews.firstMatch
        web.descendants(matching: .any)["Draw"].firstMatch.tap()  // a switch for iPadOS, as it stays pressed
        // One stroke on the screen in its frame, and one next to it.
        for (from, to) in [((0.4, 0.3), (0.6, 0.4)), ((0.75, 0.5), (0.95, 0.6))] {
            web.coordinate(withNormalizedOffset: CGVector(dx: from.0, dy: from.1))
                .press(forDuration: 0.05, thenDragTo: web.coordinate(withNormalizedOffset: CGVector(dx: to.0, dy: to.1)))
        }
        keep("ink on the board")
        app.buttons["Send view"].tap()
        // The board stays open and follows the change, and an answer on a page is offered.
        XCTAssertTrue(app.webViews.staticTexts["Welcome back"].waitForExistence(timeout: 15))
        let answer = app.buttons["New from Claude"]
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        keep("answer while on the board")
        answer.tap()
        XCTAssertTrue(app.buttons["Send"].waitForExistence(timeout: 5))
        XCTAssertFalse(answer.exists)
    }

    private func keep(_ name: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
