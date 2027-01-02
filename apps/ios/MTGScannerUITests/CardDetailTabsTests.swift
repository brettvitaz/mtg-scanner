import XCTest

@MainActor
final class CardDetailTabsTests: XCTestCase {
    /// The Table tab looks like a button for the scan, so it must not sit below a card.
    func testACardHidesTheTabsAndGoingBackShowsThem() {
        continueAfterFailure = false
        let app = XCUIApplication()
        showFixture("selection-results", in: app)
        let table = app.tabBars.buttons["Table"]
        XCTAssertTrue(table.appears(within: 5))

        app.cells.element(boundBy: 1).tap()
        XCTAssertTrue(app.buttons["card-detail-edit"].appears(within: 5))
        XCTAssertTrue(table.disappears(within: 5))
        let screen = XCTAttachment(screenshot: app.screenshot())
        screen.name = "card-detail-without-tabs"
        screen.lifetime = .keepAlways
        add(screen)

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(table.appears(within: 5))
        XCTAssertTrue(app.tabBars.buttons["Results"].isSelected)
    }
}
