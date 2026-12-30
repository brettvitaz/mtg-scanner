import XCTest

@MainActor
final class ConfidenceFilterTests: XCTestCase {
    func testToggleShowsOnlyLowConfidenceCardsUntilReset() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UI_PREVIEW_ROUTE", "confidence-results"]
        app.launch()
        defer { app.terminate() }

        let settled = app.staticTexts["Counterspell"]
        let uncertain = app.staticTexts["The One Ring"]
        XCTAssertTrue(settled.waitForExistence(timeout: 10))
        openFilter(in: app)
        let toggle = app.switches["Show low-confidence matches"]
        for _ in 0..<8 where !toggle.isHittable { app.swipeUp() }
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        attachScreenshot(of: app, named: "confidence-filter-on")
        closeFilter(in: app)

        XCTAssertTrue(settled.waitForNonExistence(timeout: 5))
        XCTAssertTrue(uncertain.exists)
        attachScreenshot(of: app, named: "confidence-filtered-list")

        openFilter(in: app)
        app.buttons["price-filter-reset"].tap()
        closeFilter(in: app)
        XCTAssertTrue(settled.waitForExistence(timeout: 5))
    }

    private func openFilter(in app: XCUIApplication) {
        app.buttons["Filter cards"].tap()
        XCTAssertTrue(app.buttons["price-filter-done"].waitForExistence(timeout: 5))
    }

    private func closeFilter(in app: XCUIApplication) {
        app.buttons["price-filter-done"].tap()
        XCTAssertTrue(app.buttons["price-filter-done"].waitForNonExistence(timeout: 5))
    }

    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
