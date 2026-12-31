import XCTest

/// Stops at the review page: opening Card Kingdom would load the live site.
@MainActor
final class CardKingdomSendTests: XCTestCase {
    func testSendPageGoesBackToTheSameSelection() {
        let app = openSendPage(exactPrintings: true)
        defer { app.terminate() }
        XCTAssertFalse(app.buttons["Cancel"].exists)
        XCTAssertFalse(app.buttons["Library"].exists, "Only Back should leave the page")
        let button = app.buttons["Open Card Kingdom"].frame
        let card = app.cells.firstMatch.frame
        XCTAssertEqual(button.minX, card.minX, accuracy: 1)
        XCTAssertEqual(button.maxX, card.maxX, accuracy: 1)
        attachScreenshot(of: app, named: "send-review")
        // The choice is remembered between runs, so pick each one.
        choose("Exact printing", in: app)
        reveal(app.staticTexts["1 Card 1: A long card name for selection layout checks [C17] 1"], in: app)
        choose("Card name", in: app)
        reveal(app.staticTexts["1 Card 1: A long card name for selection layout checks"], in: app)

        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Exit selection mode"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Send to Card Kingdom"].isEnabled)
        XCTAssertTrue(app.buttons["Library"].exists)
        attachScreenshot(of: app, named: "send-returned")
    }

    func testSendPageOffersOnlyNamesWhenExactPrintingsAreOff() {
        let app = openSendPage(exactPrintings: false)
        defer { app.terminate() }
        XCTAssertFalse(app.buttons["Exact printing"].exists)
        attachScreenshot(of: app, named: "send-review-names")
        reveal(app.staticTexts["1 Card 1: A long card name for selection layout checks"], in: app)
    }

    private func openSendPage(exactPrintings: Bool) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-UI_PREVIEW_ROUTE", "selection-results",
            "-card_kingdom_send_exact_printings", exactPrintings ? "YES" : "NO"
        ]
        app.launch()

        XCTAssertTrue(app.buttons["More options"].waitForExistence(timeout: 10))
        app.buttons["More options"].tap()
        app.buttons["Select"].tap()
        let send = app.buttons["Send to Card Kingdom"]
        XCTAssertFalse(send.isEnabled)
        app.buttons["Select All"].tap()
        attachScreenshot(of: app, named: "send-selection")
        send.tap()
        XCTAssertTrue(app.buttons["Open Card Kingdom"].waitForExistence(timeout: 5))
        return app
    }

    private func choose(_ format: String, in app: XCUIApplication) {
        for _ in 0..<4 where !app.buttons[format].isHittable { app.swipeDown() }
        app.buttons[format].tap()
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.exists)
    }

    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
