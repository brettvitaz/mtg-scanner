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
        reveal(app.staticTexts[exactLine], in: app)
        choose("Card name", in: app)
        reveal(app.staticTexts[nameLine], in: app)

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
        reveal(app.staticTexts[nameLine], in: app)
    }

    func testCollectionFollowsTheExactPrintingsSetting() {
        checkSetting(route: "selection-collection", list: "Trade Binder")
    }

    func testDeckFollowsTheExactPrintingsSetting() {
        checkSetting(route: "selection-deck", list: "Commander Deck")
    }

    func testTurningOnExactPrintingsInSettingsChangesTheSendPage() {
        let app = show(route: "selection-results", exactPrintings: false)
        XCTAssertTrue(app.buttons["Settings"].firstMatch.appears(within: 10))
        app.buttons["Settings"].firstMatch.tap()
        let toggle = app.switches["send-exact-printings"]
        XCTAssertTrue(toggle.appears(within: 5))
        let window = app.windows.firstMatch.frame
        for _ in 0..<8 where !toggle.isOnScreen || !window.contains(toggle.frame) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertEqual(toggle.value as? String, "0")
        // The whole row is the switch element; its center is outside the thumb.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(toggle.waitUntil("value == '1'", timeout: 5))
        attachScreenshot(of: app, named: "send-setting-on")

        app.buttons["Results"].firstMatch.tap()
        sendAll(in: app)
        // Nothing is chosen here: turning the setting on starts from exact printing.
        XCTAssertTrue(app.buttons["Exact printing"].isSelected)
        reveal(app.staticTexts[exactLine], in: app)
    }

    private let nameLine = "1 Card 1: A long card name for selection layout checks"
    private var exactLine: String { "\(nameLine) [C17] 1" }

    private func checkSetting(route: String, list: String) {
        for exactPrintings in [false, true] {
            let app = openSendPage(exactPrintings: exactPrintings, route: route, list: list)
            XCTAssertEqual(app.buttons["Exact printing"].exists, exactPrintings)
            // The choice is remembered between runs, so pick it.
            if exactPrintings { choose("Exact printing", in: app) }
            reveal(app.staticTexts[exactPrintings ? exactLine : nameLine], in: app)
        }
    }

    private func openSendPage(
        exactPrintings: Bool, route: String = "selection-results", list: String? = nil
    ) -> XCUIApplication {
        let app = show(route: route, exactPrintings: exactPrintings)
        if let list {
            XCTAssertTrue(app.buttons["Library"].firstMatch.appears(within: 10))
            app.buttons["Library"].firstMatch.tap()
            let row = app.staticTexts[list].firstMatch
            XCTAssertTrue(row.appears(within: 5))
            row.tap()
            XCTAssertTrue(app.navigationBars["Library"].disappears(within: 5))
        }
        sendAll(in: app)
        return app
    }

    private func show(route: String, exactPrintings: Bool) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        showFixture(route, in: app,
                    defaults: ["card_kingdom_send_exact_printings": exactPrintings ? "YES" : "NO"])
        return app
    }

    private func sendAll(in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["More options"].appears(within: 10))
        app.buttons["More options"].tap()
        app.buttons["Select"].tap()
        let send = app.buttons["Send to Card Kingdom"]
        XCTAssertFalse(send.isEnabled)
        app.buttons["Select All"].tap()
        attachScreenshot(of: app, named: "send-selection")
        send.tap()
        XCTAssertTrue(app.buttons["Open Card Kingdom"].appears(within: 5))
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
