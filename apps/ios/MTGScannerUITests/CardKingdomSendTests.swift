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
        reveal(app.staticTexts[exactLine], in: app)
        choose("Card name", in: app)
        reveal(app.staticTexts[nameLine], in: app)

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
        reveal(app.staticTexts[nameLine], in: app)
    }

    func testCollectionFollowsTheExactPrintingsSetting() {
        checkSetting(route: "selection-collection", list: "Trade Binder")
    }

    func testDeckFollowsTheExactPrintingsSetting() {
        checkSetting(route: "selection-deck", list: "Commander Deck")
    }

    func testTurningOnExactPrintingsInSettingsChangesTheSendPage() {
        let app = launch(route: "selection-results", exactPrintings: false)
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Settings"].firstMatch.tap()
        let toggle = app.switches["send-exact-printings"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let window = app.windows.firstMatch.frame
        for _ in 0..<8 where !toggle.isHittable || !window.contains(toggle.frame) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertEqual(toggle.value as? String, "0")
        // The whole row is the switch element; its center is outside the thumb.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let isOn = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [isOn], timeout: 5), .completed)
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
            app.terminate()
        }
    }

    private func openSendPage(
        exactPrintings: Bool, route: String = "selection-results", list: String? = nil
    ) -> XCUIApplication {
        let app = launch(route: route, exactPrintings: exactPrintings)
        if let list {
            XCTAssertTrue(app.buttons["Library"].firstMatch.waitForExistence(timeout: 10))
            app.buttons["Library"].firstMatch.tap()
            let row = app.staticTexts[list].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
            XCTAssertTrue(app.navigationBars["Library"].waitForNonExistence(timeout: 5))
        }
        sendAll(in: app)
        return app
    }

    private func launch(route: String, exactPrintings: Bool) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-UI_PREVIEW_ROUTE", route,
            "-card_kingdom_send_exact_printings", exactPrintings ? "YES" : "NO"
        ]
        app.launch()
        return app
    }

    private func sendAll(in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["More options"].waitForExistence(timeout: 10))
        app.buttons["More options"].tap()
        app.buttons["Select"].tap()
        let send = app.buttons["Send to Card Kingdom"]
        XCTAssertFalse(send.isEnabled)
        app.buttons["Select All"].tap()
        attachScreenshot(of: app, named: "send-selection")
        send.tap()
        XCTAssertTrue(app.buttons["Open Card Kingdom"].waitForExistence(timeout: 5))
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
