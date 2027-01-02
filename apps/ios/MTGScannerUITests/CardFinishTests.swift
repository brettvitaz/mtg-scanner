import XCTest

@MainActor
final class CardFinishTests: XCTestCase {
    private let app = XCUIApplication()
    private let runID = UUID().uuidString

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testEditFinishPersistsAfterRelaunch() {
        closeAppAtEnd()
        addTeardownBlock { @MainActor [app, runID] in
            XCTContext.runActivity(named: "Final screen, including failures") { activity in
                let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                screenshot.name = "workflow-end"
                screenshot.lifetime = .keepAlways
                activity.add(screenshot)
            }
            app.terminate()
            app.launchEnvironment["UI_TEST_RUN_ID"] = runID
            app.launchEnvironment["UI_TEST_MODE"] = "cleanup"
            app.launch()
            XCTAssertTrue(app.staticTexts["ui-test-cleanup"].appears(within: 10))
        }
        launch(mode: "fresh")
        openSavedCard()
        assertFinish("Non-foil")
        capture("initial-detail")

        app.buttons["card-detail-edit"].tap()
        XCTAssertTrue(app.buttons["card-edit-save"].appears(within: 5))
        // The artwork can leave Options below the screen, and the list only creates the switch once it is near.
        app.collectionViews.firstMatch.swipeUp()
        let foil = app.switches["card-edit-foil"]
        XCTAssertTrue(foil.appears(within: 5))
        XCTAssertTrue(foil.isHittable)
        XCTAssertEqual(foil.value as? String, "0")
        // SwiftUI exposes the whole row as a switch; its center is outside the thumb.
        foil.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(foil.waitUntil("value == '1'", timeout: 5))
        capture("editor")
        app.buttons["card-edit-save"].tap()
        XCTAssertTrue(foil.disappears(within: 5), "Save must dismiss the editor")
        assertFinish("Foil")
        capture("saved-detail")

        app.terminate()
        launch(mode: "resume")
        openSavedCard()
        assertFinish("Foil")
        capture("relaunched-detail")
    }

    func testAFoilOnlyPrintingExplainsItsFinish() {
        closeAppAtEnd()
        showFixture("foil-marks", in: app)
        let marks = app.buttons.matching(identifier: "verify-foil")
        XCTAssertTrue(marks.element(boundBy: 1).appears(within: 5))
        capture("foil-marks")
        marks.element(boundBy: 1).tap()
        XCTAssertTrue(app.descendants(matching: .any)["verify-finish-reason"].firstMatch.appears(within: 5))
        capture("foil-only-reason")
    }

    func testADoubleTapInResultsKeepsTheFinish() {
        closeAppAtEnd()
        showFixture("selection-results", in: app)
        let row = app.cells.element(boundBy: 1)
        XCTAssertTrue(row.appears(within: 5))
        row.doubleTap()
        let foil = app.buttons["verify-foil"]
        XCTAssertTrue(foil.appears(within: 5))
        XCTAssertFalse(foil.isSelected, "A habitual double tap must not change the card being checked")
    }

    /// Call before adding other teardown blocks: the first one added runs last, and it runs even when a check in
    /// another one fails. The next test would take an app left open for the one that shows fixtures.
    private func closeAppAtEnd() {
        addTeardownBlock { @MainActor [app] in app.terminate() }
    }

    private func launch(mode: String) {
        app.launchEnvironment["UI_TEST_RUN_ID"] = runID
        app.launchEnvironment["UI_TEST_MODE"] = mode
        app.launch()
    }

    private func openSavedCard() {
        let card = app.buttons["ui-test-saved-card"]
        XCTAssertTrue(card.appears(within: 10))
        card.tap()
        XCTAssertTrue(app.buttons["card-detail-edit"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["Card Kingdom Prices"].appears(within: 5),
                      "The production price request must receive the offline fixture")
    }

    private func assertFinish(_ expected: String) {
        let finish = app.otherElements["card-detail-finish"]
        XCTAssertTrue(finish.waitUntil("value == %@", expected, timeout: 5),
                      "Expected saved finish \(expected); found \(finish.debugDescription)")
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
