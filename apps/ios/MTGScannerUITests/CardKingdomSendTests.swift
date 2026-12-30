import XCTest

/// Stops at the review screen: continuing would open Card Kingdom's live site.
@MainActor
final class CardKingdomSendTests: XCTestCase {
    func testSelectedCardsReachReview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UI_PREVIEW_ROUTE", "pricing-results"]
        app.launch()
        defer { app.terminate() }

        XCTAssertTrue(app.buttons["More options"].waitForExistence(timeout: 5))
        app.buttons["More options"].tap()
        app.buttons["Select"].tap()
        XCTAssertFalse(app.buttons["Send to Card Kingdom"].isEnabled)
        app.buttons["Select All"].tap()
        attachScreenshot(of: app, named: "send-selection")
        app.buttons["Send to Card Kingdom"].tap()

        XCTAssertTrue(app.navigationBars["Send to Card Kingdom"].waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "send-review")
        reveal(app.staticTexts["4 Sheoldred, the Apocalypse [DMU]"], in: app)
        for _ in 0..<4 where !app.buttons["Card name"].isHittable { app.swipeDown() }
        app.buttons["Card name"].tap()
        reveal(app.staticTexts["4 Sheoldred, the Apocalypse"], in: app)
        XCTAssertTrue(app.buttons["Open Card Kingdom"].isEnabled)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Send to Card Kingdom"].waitForExistence(timeout: 5))
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 where !element.exists { app.swipeUp() }
        XCTAssertTrue(element.exists)
    }

    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
