import XCTest

@MainActor
final class ConfidenceFilterTests: XCTestCase {
    func testToggleShowsOnlyLowConfidenceCardsUntilReset() {
        continueAfterFailure = false
        let app = XCUIApplication()
        showFixture("confidence-results", in: app)

        let settled = app.staticTexts["Counterspell"]
        let uncertain = app.staticTexts["The One Ring"]
        XCTAssertTrue(settled.appears(within: 10))
        openFilter(in: app)
        let toggle = app.switches["Show low-confidence matches"]
        for _ in 0..<8 where !toggle.isOnScreen { app.swipeUp() }
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        attachScreenshot(of: app, named: "confidence-filter-on")
        closeFilter(in: app)

        XCTAssertTrue(settled.disappears(within: 5))
        XCTAssertTrue(uncertain.exists)
        attachScreenshot(of: app, named: "confidence-filtered-list")

        openFilter(in: app)
        let reset = app.buttons["price-filter-reset"]
        for _ in 0..<8 where !reset.isOnScreen { app.swipeUp() }
        reset.tap()
        closeFilter(in: app)
        XCTAssertTrue(settled.appears(within: 5))
    }

    private func openFilter(in app: XCUIApplication) {
        app.buttons["Filter cards"].tap()
        XCTAssertTrue(app.buttons["price-filter-done"].appears(within: 5))
    }

    private func closeFilter(in app: XCUIApplication) {
        app.buttons["price-filter-done"].tap()
        XCTAssertTrue(app.buttons["price-filter-done"].disappears(within: 5))
    }

    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
