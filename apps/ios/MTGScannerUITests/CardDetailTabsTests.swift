import XCTest

/// The Table tab looks like a button for the scan, so it must not sit below a card.
@MainActor
final class CardDetailTabsTests: XCTestCase {
    private let app = XCUIApplication()
    private var tabs: XCUIElement { app.tabBars.firstMatch }
    private var edit: XCUIElement { app.buttons["card-detail-edit"] }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testACardInACollectionShowsItsDetailsWithoutTabs() {
        showFixture("selection-collection", in: app)
        XCTAssertTrue(tabs.appears(within: 5))
        app.tabBars.buttons["Library"].tap()
        let binder = app.staticTexts["Trade Binder"]
        XCTAssertTrue(binder.appears(within: 5))
        binder.tap()
        XCTAssertTrue(app.buttons["More options"].appears(within: 5))

        app.cells.element(boundBy: 1).tap()
        XCTAssertTrue(edit.appears(within: 5), "Collections open the details, not Verify")
        XCTAssertTrue(tabs.disappears(within: 5))
        goBack()
        XCTAssertTrue(tabs.appears(within: 5))
        XCTAssertTrue(app.tabBars.buttons["Library"].isSelected)
    }

    func testTheTabsStayHiddenFromVerifyToTheDetails() {
        showFixture("selection-results", in: app)
        XCTAssertTrue(tabs.appears(within: 5))
        app.cells.element(boundBy: 1).tap()
        let details = app.buttons["verify-details"]
        XCTAssertTrue(details.appears(within: 5))
        XCTAssertTrue(tabs.disappears(within: 5))

        details.tap()
        XCTAssertTrue(edit.appears(within: 5))
        XCTAssertFalse(tabs.exists)
        goBack()
        XCTAssertTrue(details.appears(within: 5))
        XCTAssertFalse(tabs.exists)
        goBack()
        XCTAssertTrue(tabs.appears(within: 5))
        XCTAssertTrue(app.tabBars.buttons["Results"].isSelected)
    }

    func testMovingACardFromItsDetailsContinuesWithTheNextCard() {
        showFixture("selection-results", in: app)
        app.cells.element(boundBy: 1).tap()
        let name = app.buttons["verify-name"]
        XCTAssertTrue(name.appears(within: 5))
        let moved = name.label
        app.buttons["verify-details"].tap()
        XCTAssertTrue(edit.appears(within: 5))

        app.swipeUp()
        app.buttons["Move…"].tap()
        let destination = app.buttons["Destination, Choose Collection or Deck"]
        XCTAssertTrue(destination.appears(within: 5))
        destination.tap()
        let binder = app.staticTexts["Trade Binder"]
        XCTAssertTrue(binder.appears(within: 5))
        binder.tap()
        let move = app.buttons["Move"]
        XCTAssertTrue(move.waitUntil("isEnabled == true AND isHittable == true", timeout: 5))
        move.tap()

        XCTAssertTrue(name.appears(within: 5), "Verify goes on instead of ending")
        XCTAssertNotEqual(name.label, moved)
    }

    private func goBack() {
        app.navigationBars.buttons.firstMatch.tap()
    }
}
