import XCTest

/// Swipes decide cards in Verify, so none of them may close it, not even one that comes after the last card.
@MainActor
final class VerifyBackSwipeTests: XCTestCase {
    private let app = XCUIApplication()
    private var accept: XCUIElement { app.buttons["verify-accept"] }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testASwipeAfterTheLastCardKeepsVerifyOpen() {
        openVerify()
        swipePastTheLastCard()

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["More options"].appears(within: 5))
        for card in ["Protection", "Counterspell"] {
            let accepted = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'accepted'", card)
            XCTAssertTrue(app.descendants(matching: .any).matching(accepted).firstMatch.appears(within: 5),
                          "\(card) keeps its decision")
        }
    }

    func testPrintingsCanStillBeSwipedBackToVerify() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("iOS 18 doesn't take a test's swipe as one from the edge") }
        openVerify()
        app.buttons["verify-printing"].tap()
        XCTAssertTrue(accept.disappears(within: 5))
        settle()
        swipeRight(from: 2, velocity: .default)
        XCTAssertTrue(accept.appears(within: 5))

        swipePastTheLastCard()
    }

    func testSwipingBackWorksInResultsOnceVerifyIsClosed() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("iOS 18 doesn't take a test's swipe as one from the edge") }
        openVerify()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["More options"].appears(within: 5))

        app.staticTexts["Counterspell"].press(forDuration: 1.2)
        let details = app.buttons["Show Details"]
        XCTAssertTrue(details.appears(within: 5))
        details.tap()
        XCTAssertTrue(app.buttons["card-detail-edit"].appears(within: 5))
        settle()
        swipeRight(from: 2, velocity: .default)
        XCTAssertTrue(app.buttons["More options"].appears(within: 5))
    }

    private func openVerify() {
        addTeardownBlock { @MainActor [app] in app.terminate() }
        showFixture("verify-results", in: app)
        app.buttons["More options"].tap()
        app.buttons["results-verify"].tap()
        XCTAssertTrue(accept.appears(within: 5))
        // Swipes made while the page is still opening decide nothing.
        settle()
    }

    private func swipePastTheLastCard() {
        for _ in 0..<2 { swipeRight(from: 110, velocity: .fast) }
        XCTAssertTrue(app.navigationBars["Verify"].appears(within: 5), "Both cards are decided")

        swipeRight(from: 2, velocity: .fast)
        swipeRight(from: 110, velocity: .fast)
        XCTAssertFalse(app.buttons["More options"].appears(within: 2), "Only the Back button closes Verify")
        XCTAssertTrue(app.navigationBars["Verify"].exists)
    }

    private func swipeRight(from edge: CGFloat, velocity: XCUIGestureVelocity) {
        // Low on the page, beside the picture and the buttons.
        let start = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: edge, dy: app.frame.maxY - 60))
        start.press(forDuration: 0, thenDragTo: start.withOffset(CGVector(dx: 260, dy: 0)),
                    withVelocity: velocity, thenHoldForDuration: 0)
    }
}
