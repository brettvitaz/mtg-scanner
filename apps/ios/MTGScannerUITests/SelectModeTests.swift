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

        // The first cell is the count of cards.
        for index in 1...3 { app.cells.element(boundBy: index).tap() }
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
        app.cells.element(boundBy: 1).tap()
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
        app.toggleListSearch()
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
        checkKeyboardStaysDownAfterSending(in: app)
        app.buttons["Deselect All"].tap()
        XCTAssertTrue(app.navigationBars["Select Cards"].appears(within: 5))
    }

    func testDeletingInResultsKeepsAPickedCardHiddenByTheSearch() {
        checkDeletingKeepsHiddenCard(in: openResults())
    }

    func testDeletingInACollectionKeepsAPickedCardHiddenByTheSearch() {
        checkDeletingKeepsHiddenCard(in: openList("Trade Binder", route: "selection-collection"))
    }

    func testKeyboardStaysDownAfterSendingFromACollection() {
        checkSendingFromASearch(in: openList("Trade Binder", route: "selection-collection"))
    }

    func testKeyboardStaysDownAfterSendingFromADeck() {
        checkSendingFromASearch(in: openList("Commander Deck", route: "selection-deck"))
    }

    func testOpeningSearchRaisesTheKeyboardEveryTime() {
        let app = openResults()
        for _ in 0..<2 {
            app.toggleListSearch()
            XCTAssertTrue(app.keyboards.firstMatch.appears(within: 5))
            app.toggleListSearch()
            XCTAssertTrue(app.keyboards.firstMatch.disappears(within: 5))
        }
    }

    func testOpeningAddCardRaisesTheKeyboardEveryTime() {
        let app = openList("Trade Binder", route: "selection-collection")
        for _ in 0..<2 {
            app.buttons["More options"].tap()
            app.buttons["Add card manually"].tap()
            XCTAssertTrue(app.navigationBars["Add Card"].appears(within: 5))
            XCTAssertTrue(app.keyboards.firstMatch.appears(within: 5))
            app.navigationBars["Add Card"].buttons["Cancel"].tap()
            XCTAssertTrue(app.navigationBars["Add Card"].disappears(within: 5))
        }
    }

    private func checkDeletingKeepsHiddenCard(in app: XCUIApplication) {
        let hidden = app.staticTexts["Card 30: A long card name for selection layout checks"]
        let deleted = app.staticTexts["Card 29: A long card name for selection layout checks"]
        app.toggleListSearch()
        app.buttons["Select"].tap()
        XCTAssertTrue(app.navigationBars["Select Cards"].appears(within: 5))
        hidden.tap()
        XCTAssertTrue(app.navigationBars["1 Selected"].appears(within: 5))
        app.textFields.firstMatch.tap()
        app.typeText("Card 29")
        XCTAssertTrue(hidden.disappears(within: 5))
        deleted.tap()
        XCTAssertTrue(app.navigationBars["1 Selected"].appears(within: 5), "The hidden card does not count")
        app.textFields.firstMatch.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.disappears(within: 5))
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.alerts["Delete 1 card(s)?"].appears(within: 5))
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Select"].appears(within: 5))
        app.toggleListSearch()
        XCTAssertTrue(hidden.appears(within: 5))
        XCTAssertFalse(deleted.exists)
    }

    private func checkSendingFromASearch(in app: XCUIApplication) {
        app.toggleListSearch()
        XCTAssertTrue(app.textFields.firstMatch.appears(within: 5))
        app.typeText("Card 30")
        app.buttons["Select"].tap()
        app.buttons["Select All"].tap()
        XCTAssertTrue(app.navigationBars["1 Selected"].appears(within: 5))
        checkKeyboardStaysDownAfterSending(in: app)
    }

    private func checkKeyboardStaysDownAfterSending(in app: XCUIApplication) {
        app.buttons["Send to Card Kingdom"].tap()
        XCTAssertTrue(app.buttons["Open Card Kingdom"].appears(within: 5))
        app.navigationBars.buttons["1 Selected"].tap()
        XCTAssertTrue(app.buttons["Send to Card Kingdom"].appears(within: 5))
        settle()
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Coming back from a page is not a new search")
    }

    private let actions = ["Copy…", "Move…", "Send to Card Kingdom", "Toggle Foil", "Export", "Delete"]

    private func openResults() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        showFixture("selection-results", in: app)
        XCTAssertTrue(app.buttons["Select"].appears(within: 10))
        return app
    }

    private func openList(_ name: String, route: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        showFixture(route, in: app)
        XCTAssertTrue(app.buttons["Library"].firstMatch.appears(within: 10))
        app.buttons["Library"].firstMatch.tap()
        let row = app.staticTexts[name].firstMatch
        XCTAssertTrue(row.appears(within: 5))
        row.tap()
        XCTAssertTrue(app.buttons["Select"].appears(within: 5))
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
