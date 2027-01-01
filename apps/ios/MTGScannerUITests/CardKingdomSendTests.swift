import XCTest

/// Stops at the review page: opening Card Kingdom would load the live site.
@MainActor
final class CardKingdomSendTests: XCTestCase {
    func testSendPageGoesBackToTheSameSelection() {
        let app = openSendPage(exactPrintings: true)
        XCTAssertFalse(app.buttons["Cancel"].exists)
        XCTAssertFalse(app.buttons["Library"].exists, "Only Back should leave the page")
        let button = app.buttons["Open Card Kingdom"]
        let card = app.cells.firstMatch
        // The page may still be sliding in.
        XCTAssertTrue(waitUntil(timeout: 5) {
            abs(button.frame.minX - card.frame.minX) <= 1 && abs(button.frame.maxX - card.frame.maxX) <= 1
        }, "Button \(button.frame) must line up with card \(card.frame)")
        attachScreenshot(of: app, named: "send-review")
        // The choice is remembered between runs, so pick each one.
        choose("Exact printing", in: app)
        reveal(app.staticTexts["1 Card 1: A long card name for selection layout checks [C17] 1"], in: app)
        choose("Card name", in: app)
        reveal(app.staticTexts["1 Card 1: A long card name for selection layout checks"], in: app)

        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Exit selection mode"].appears(within: 5))
        XCTAssertTrue(app.buttons["Send to Card Kingdom"].isEnabled)
        XCTAssertTrue(app.buttons["Library"].appears(within: 5))
        attachScreenshot(of: app, named: "send-returned")
    }

    func testSendPageOffersOnlyNamesWhenExactPrintingsAreOff() {
        let app = openSendPage(exactPrintings: false)
        XCTAssertFalse(app.buttons["Exact printing"].exists)
        attachScreenshot(of: app, named: "send-review-names")
        reveal(app.staticTexts["1 Card 1: A long card name for selection layout checks"], in: app)
    }

    private func openSendPage(exactPrintings: Bool) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        showFixture("selection-results", in: app,
                    defaults: ["card_kingdom_send_exact_printings": exactPrintings ? "YES" : "NO"])

        XCTAssertTrue(app.buttons["More options"].appears(within: 10))
        app.buttons["More options"].tap()
        app.buttons["Select"].tap()
        let send = app.buttons["Send to Card Kingdom"]
        XCTAssertFalse(send.isEnabled)
        app.buttons["Select All"].tap()
        attachScreenshot(of: app, named: "send-selection")
        send.tap()
        XCTAssertTrue(app.buttons["Open Card Kingdom"].appears(within: 5))
        return app
    }

    private func choose(_ format: String, in app: XCUIApplication) {
        for _ in 0..<4 where !app.buttons[format].isOnScreen { app.swipeDown() }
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
