import XCTest

/// Undo must be there after every kind of delete, also while the search keyboard is open.
@MainActor
final class UndoDeleteTests: XCTestCase {
    private let app = XCUIApplication()

    private var card: XCUIElement { app.staticTexts["Card 30: A long card name for selection layout checks"] }

    override func setUp() {
        continueAfterFailure = false
    }

    func testDeletingInResultsWhileTypingASearchCanBeUndone() {
        showFixture("selection-results", in: app)
        app.tabBars.buttons["Results"].tap()
        assertDeleteWhileTypingCanBeUndone(in: "Results")
    }

    func testDeletingInACollectionWhileTypingASearchCanBeUndone() {
        openCollection()
        assertDeleteWhileTypingCanBeUndone(in: "Trade Binder")
    }

    func testUndoThatIsAlreadyShownWorksWhileTypingASearch() {
        openCollection()
        XCTAssertTrue(card.appears(within: 5))
        swipeToDeleteCard()
        XCTAssertTrue(undoButton(in: "Trade Binder").appears(within: 3))
        startSearch()
        undoButton(in: "Trade Binder").tap()
        XCTAssertTrue(card.appears(within: 3), "Undo must bring the card back while the search is being typed")
        XCTAssertTrue(undoButton(in: "Trade Binder").disappears(within: 3))
    }

    func testDeletingFromTheRowMenuCanBeUndone() {
        openCollection()
        XCTAssertTrue(card.appears(within: 5))
        card.press(forDuration: 1)
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.appears(within: 3))
        delete.tap()
        let confirm = app.alerts.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.appears(within: 3))
        confirm.tap()
        XCTAssertTrue(undoButton(in: "Trade Binder").appears(within: 3))
        undoButton(in: "Trade Binder").tap()
        XCTAssertTrue(undoButton(in: "Trade Binder").disappears(within: 3))
        XCTAssertTrue(card.appears(within: 3))
    }

    func testUndoMakesWayForSelectingAndComesBack() {
        openCollection()
        XCTAssertTrue(card.appears(within: 5))
        swipeToDeleteCard()
        let undo = undoButton(in: "Trade Binder")
        XCTAssertTrue(undo.appears(within: 3))
        app.buttons["Select"].tap()
        XCTAssertTrue(undo.disappears(within: 3))
        app.buttons["Done"].tap()
        XCTAssertTrue(undo.appears(within: 3))
    }

    func testTheLastCardScrollsClearOfUndo() {
        openCollection()
        XCTAssertTrue(card.appears(within: 5))
        swipeToDeleteCard()
        let undo = undoButton(in: "Trade Binder")
        XCTAssertTrue(undo.appears(within: 3))
        for _ in 0..<6 { app.swipeUp(velocity: .fast) }
        let last = app.cells.containing(.staticText, identifier: "Card 1: A long card name for selection layout checks")
        XCTAssertTrue(last.firstMatch.exists)
        XCTAssertLessThanOrEqual(last.firstMatch.frame.maxY, undo.frame.minY)
    }

    private func assertDeleteWhileTypingCanBeUndone(in name: String, line: UInt = #line) {
        XCTAssertTrue(card.appears(within: 5), line: line)
        startSearch()
        swipeToDeleteCard()
        XCTAssertTrue(undoButton(in: name).appears(within: 3), "Undo must appear while typing", line: line)
        undoButton(in: name).tap()
        XCTAssertTrue(card.appears(within: 3), "Undo must bring the card back", line: line)
        XCTAssertTrue(undoButton(in: name).disappears(within: 3), line: line)
    }

    private func openCollection() {
        showFixture("selection-collection", in: app)
        app.tabBars.buttons["Library"].tap()
        app.staticTexts["Trade Binder"].firstMatch.tap()
    }

    /// Leaves the cursor in the search field. Typing fails when the field has no focus.
    private func startSearch() {
        app.toggleListSearch()
        let field = app.textFields["Search by title or set"]
        XCTAssertTrue(field.waitUntil("hasKeyboardFocus == true", timeout: 3))
        field.typeText("Card 30")
    }

    private func swipeToDeleteCard() {
        card.swipeLeft()
        let delete = app.buttons["Delete"].firstMatch
        if delete.appears(within: 1) { delete.tap() }
        XCTAssertTrue(card.disappears(within: 3))
    }

    private func undoButton(in name: String) -> XCUIElement {
        app.buttons["Undo delete in \(name)"]
    }
}
