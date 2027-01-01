import XCTest

@MainActor
final class SelectModeTests: XCTestCase {
    func testSelectingCardsInResults() {
        let app = openResults()
        app.buttons["Select"].tap()
        XCTAssertTrue(app.navigationBars["Select Cards"].appears(within: 5))
        XCTAssertTrue(app.buttons["Library"].disappears(within: 5), "The tab bar makes room for the actions")
        XCTAssertFalse(app.buttons["More options"].exists)
        for action in actions {
            XCTAssertTrue(app.buttons[action].isOnScreen, action)
            XCTAssertFalse(app.buttons[action].isEnabled, action)
        }
        attachScreenshot(of: app, named: "select-none")

        for index in 0..<3 { app.cells.element(boundBy: index).tap() }
        XCTAssertTrue(app.navigationBars["3 Selected"].appears(within: 5))
        for action in actions { XCTAssertTrue(app.buttons[action].isEnabled, action) }
        attachScreenshot(of: app, named: "select-three")

        app.buttons["Delete"].tap()
        XCTAssertTrue(app.alerts["Delete 3 card(s)?"].appears(within: 5))
        app.alerts.buttons["Cancel"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Library"].appears(within: 5))
        XCTAssertTrue(app.buttons["Select"].exists)
        attachScreenshot(of: app, named: "select-done")
    }

    func testDeletingRemovesOnlyTheSelectedCardAndLeavesSelectMode() {
        let app = openResults()
        app.buttons["Select"].tap()
        XCTAssertTrue(app.navigationBars["Select Cards"].appears(within: 5))
        app.cells.firstMatch.tap()
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.alerts.buttons["Delete"].appears(within: 5))
        app.alerts.buttons["Delete"].tap()
        let card = app.staticTexts["Card 30: A long card name for selection layout checks"]
        XCTAssertTrue(card.disappears(within: 5))
        XCTAssertTrue(app.buttons["Select"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["Card 29: A long card name for selection layout checks"].exists)
    }

    func testSelectAllFollowsTheSearch() {
        let app = openResults()
        app.buttons["Search"].tap()
        XCTAssertTrue(app.textFields.firstMatch.appears(within: 5))
        app.typeText("Card 30")
        app.buttons["Select"].tap()
        XCTAssertTrue(app.navigationBars["Select Cards"].appears(within: 5))
        XCTAssertEqual(app.textFields.firstMatch.value as? String, "Card 30")
        app.buttons["Select All"].tap()
        XCTAssertTrue(app.navigationBars["1 Selected"].appears(within: 5))
        XCTAssertTrue(app.buttons["Deselect All"].exists)
        XCTAssertTrue(app.keyboards.firstMatch.disappears(within: 5), "The keyboard would cover the actions")
        attachScreenshot(of: app, named: "select-search")
        app.buttons["Deselect All"].tap()
        XCTAssertTrue(app.navigationBars["Select Cards"].appears(within: 5))
    }

    private let actions = ["Copy…", "Move…", "Send to Card Kingdom", "Toggle Foil", "Export", "Delete"]

    private func openResults() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        showFixture("selection-results", in: app)
        XCTAssertTrue(app.buttons["Select"].appears(within: 10))
        return app
    }

    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        settle()
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
