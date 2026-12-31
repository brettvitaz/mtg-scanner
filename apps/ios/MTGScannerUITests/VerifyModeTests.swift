import XCTest

@MainActor
final class VerifyModeTests: XCTestCase {
    func testAcceptRejectAndFindRejectedCards() {
        let app = launchResults()
        defer { app.terminate() }
        openVerify(in: app)
        XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        attachScreenshot(of: app, named: "verify-first-card")

        app.buttons["verify-accept"].tap()
        XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 5))
        app.buttons["verify-previous"].tap()
        XCTAssertTrue(app.staticTexts["Accepted"].waitForExistence(timeout: 5))
        app.buttons["verify-reject"].tap()
        XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 5))
        app.buttons["verify-accept"].tap()

        let rejectedPass = app.buttons["verify-rejected-pass"]
        XCTAssertTrue(rejectedPass.waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "verify-summary")
        rejectedPass.tap()
        XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Rejected"].exists)
    }

    func testSwipingDecidesWithoutLeavingThePage() {
        let app = launchResults()
        defer { app.terminate() }
        openVerify(in: app)
        let picture = app.images["Recognized card"]
        XCTAssertTrue(picture.waitForExistence(timeout: 5))
        picture.swipeRight()
        XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 5))
        app.buttons["verify-previous"].tap()
        XCTAssertTrue(app.staticTexts["Accepted"].waitForExistence(timeout: 5))
        picture.swipeLeft()
        XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 5))
        app.buttons["verify-previous"].tap()
        XCTAssertTrue(app.staticTexts["Rejected"].waitForExistence(timeout: 5))
    }

    func testVerifyFromAHeldRowStartsThere() {
        let app = launchResults()
        defer { app.terminate() }
        app.staticTexts["Counterspell"].press(forDuration: 1.2)
        let start = app.buttons["Verify from Here"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.navigationBars["1 of 1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Counterspell"].exists)
    }

    func testDeletingACardCanBeUndone() {
        let app = launchResults()
        defer { app.terminate() }
        openVerify(in: app)
        let delete = app.buttons["verify-delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Retail, $34.99"].exists)
        XCTAssertTrue(app.staticTexts["Buylist, $28.00"].exists)
        delete.tap()
        XCTAssertTrue(app.navigationBars["1 of 1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Counterspell"].exists)
        attachScreenshot(of: app, named: "verify-deleted")
        app.buttons["verify-undo-delete"].tap()
        XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Teferi’s Protection"].exists)
    }

    private func openVerify(in app: XCUIApplication) {
        app.buttons["More options"].tap()
        let verify = app.buttons["results-verify"]
        XCTAssertTrue(verify.waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "results-menu")
        verify.tap()
    }

    private func launchResults() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UI_PREVIEW_ROUTE", "verify-results"]
        app.launch()
        XCTAssertTrue(app.buttons["More options"].waitForExistence(timeout: 10))
        return app
    }

    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
