import XCTest

/// Stops at the review screen: continuing would open Card Kingdom's live site.
@MainActor
final class CardKingdomSellTests: XCTestCase {
    func testSelectedCardsReachReview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-UI_PREVIEW_ROUTE", "pricing-results", "-cardKingdomListFormat", "cardName"
        ]
        app.launch()
        defer { app.terminate() }

        XCTAssertTrue(app.buttons["More options"].waitForExistence(timeout: 5))
        app.buttons["More options"].tap()
        app.buttons["Select"].tap()
        XCTAssertFalse(app.buttons["Sell…"].isEnabled)
        app.buttons["Select All"].tap()
        attachScreenshot(of: app, named: "sell-selection")
        app.buttons["Sell…"].tap()

        XCTAssertTrue(app.navigationBars["Sell Cards"].waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "sell-review")
        reveal(app.staticTexts["4 Sheoldred, the Apocalypse"], in: app)
        XCTAssertTrue(app.buttons["Open Card Kingdom"].isEnabled)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Sell…"].waitForExistence(timeout: 5))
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
