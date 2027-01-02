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

        // Back is named after the list's title.
        app.navigationBars.buttons["30 Selected"].tap()
        XCTAssertTrue(app.navigationBars["30 Selected"].appears(within: 5))
        XCTAssertTrue(app.buttons["Send to Card Kingdom"].isEnabled)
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

    private let nameLine = "1 Card 1: A long card name for selection layout checks"
    private var exactLine: String { "\(nameLine) [C17] 1" }

    /// Opens the list once: sends with the setting off, turns it on in Settings, comes back and sends again.
    private func checkSetting(route: String, list: String) {
        let app = openSendPage(exactPrintings: false, route: route, list: list)
        reveal(app.staticTexts[nameLine], in: app)
        XCTAssertFalse(app.buttons["Exact printing"].exists)

        // Back is named after the list's title.
        app.navigationBars.buttons["30 Selected"].tap()
        // The tab bar is hidden while selecting.
        XCTAssertTrue(app.buttons["Done"].appears(within: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Settings"].firstMatch.appears(within: 5))
        app.buttons["Settings"].firstMatch.tap()
        turnOnExactPrintings(in: app)

        app.buttons["Library"].firstMatch.tap()
        // The list is still open.
        XCTAssertTrue(app.buttons["Select"].appears(within: 5))
        app.buttons["Select"].tap()
        app.buttons["Select All"].tap()
        app.buttons["Send to Card Kingdom"].tap()
        // Turning the setting on clears any earlier choice, so nothing needs to be chosen here.
        XCTAssertTrue(app.buttons["Exact printing"].waitUntil("selected == true", timeout: 5))
        reveal(app.staticTexts[exactLine], in: app)
    }

    private func turnOnExactPrintings(in app: XCUIApplication) {
        let toggle = app.switches["send-exact-printings"]
        XCTAssertTrue(toggle.appears(within: 5))
        let window = app.windows.firstMatch.frame
        for _ in 0..<8 where !toggle.isOnScreen || !window.contains(toggle.frame) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertEqual(toggle.value as? String, "0")
        // The whole row is the switch element; the part that reacts is at its trailing end.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -36, dy: 0)).tap()
        XCTAssertTrue(toggle.waitUntil("value == '1'", timeout: 5))
        attachScreenshot(of: app, named: "send-setting-on")
    }

    private func openSendPage(
        exactPrintings: Bool, route: String = "selection-results", list: String? = nil
    ) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        showFixture(route, in: app,
                    defaults: ["card_kingdom_send_exact_printings": exactPrintings ? "YES" : "NO"])
        if let list {
            XCTAssertTrue(app.buttons["Library"].firstMatch.appears(within: 10))
            app.buttons["Library"].firstMatch.tap()
            let row = app.staticTexts[list].firstMatch
            XCTAssertTrue(row.appears(within: 5))
            row.tap()
            XCTAssertTrue(app.navigationBars["Library"].disappears(within: 5))
        }

        XCTAssertTrue(app.buttons["Select"].appears(within: 10))
        app.buttons["Select"].tap()
        let send = app.buttons["Send to Card Kingdom"]
        XCTAssertTrue(send.appears(within: 5))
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
