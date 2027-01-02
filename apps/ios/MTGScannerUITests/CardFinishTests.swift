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
        discardAFinishChange()
        app.terminate()
        launch(mode: "resume")
        openSavedCard()
        assertFinish("Non-foil")

        openEditor()
        switchFoil()
        capture("editor")
        saveButton.tap()
        XCTAssertTrue(saveButton.disappears(within: 5), "Save must dismiss the editor")
        assertFinish("Foil")
        capture("saved-detail")

        app.terminate()
        launch(mode: "resume")
        openSavedCard()
        assertFinish("Foil")
        capture("relaunched-detail")
    }

    func testClosingTheEditorAsksOnlyAboutUnsavedChanges() {
        showFixture("card-detail", in: app)
        openEditor()
        closeButton.tap()
        XCTAssertTrue(saveButton.disappears(within: 5), "Nothing changed, so the editor closes without asking")

        openEditor()
        switchFoil()
        closeButton.tap()
        XCTAssertTrue(app.buttons["Discard Changes"].appears(within: 5))
        capture("discard-question-button")
        keepEditing()
        XCTAssertTrue(saveButton.exists)
        XCTAssertEqual(app.switches["card-edit-foil"].value as? String, "1", "Keep Editing must keep the change")

        closeButton.tap()
        app.buttons["Discard Changes"].tap()
        XCTAssertTrue(saveButton.disappears(within: 5))
        assertFinish("Non-foil")
    }

    func testSwipingTheEditorAwayAsksOnlyAboutUnsavedChanges() {
        showFixture("card-detail", in: app)
        openEditor()
        capture("edit-card")
        swipeSheetDown("Edit Card")
        XCTAssertTrue(saveButton.disappears(within: 5), "Nothing changed, so the editor closes without asking")

        openEditor()
        switchFoil()
        swipeSheetDown("Edit Card")
        XCTAssertTrue(app.buttons["Discard Changes"].appears(within: 5))
        capture("discard-question-swipe")
        keepEditing()
        XCTAssertTrue(saveButton.exists)
        swipeSheetDown("Edit Card")
        app.buttons["Discard Changes"].tap()
        XCTAssertTrue(saveButton.disappears(within: 5))
        assertFinish("Non-foil")
    }

    func testClosingAnImportAsksOnlyWhenChoicesWouldBeLost() {
        let discard = app.buttons["Discard Import"]
        showFixture("csv-import", in: app)
        let skipAll = app.buttons["Skip All Unmatched (2)"]
        XCTAssertTrue(skipAll.waitUntil("hittable == true", timeout: 5))
        swipeSheetDown("Import CSV")
        XCTAssertTrue(skipAll.disappears(within: 5), "Nothing was chosen by hand, so it closes without asking")

        showFixture("csv-import", in: app)
        XCTAssertTrue(skipAll.waitUntil("hittable == true", timeout: 5))
        skipAll.tap()
        app.navigationBars["Import CSV"].buttons["Cancel"].tap()
        XCTAssertTrue(discard.appears(within: 5))
        capture("discard-import-button")
        keepEditing(discard: discard)
        app.buttons["Change File"].tap()
        XCTAssertTrue(discard.appears(within: 5), "Another file would replace the choices")
        keepEditing(discard: discard)

        app.buttons["Review Changes"].tap()
        XCTAssertTrue(app.navigationBars["Review Changes"].appears(within: 5))
        swipeSheetDown("Review Changes")
        XCTAssertTrue(discard.appears(within: 5), "A page without the X asks too")
        capture("discard-import-second-page")
        keepEditing(discard: discard)

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add 4'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Undo"].appears(within: 5))
        swipeSheetDown("Review Changes")
        XCTAssertTrue(app.navigationBars["Review Changes"].disappears(within: 5), "The import is saved")
        XCTAssertFalse(discard.exists)
    }

    private var saveButton: XCUIElement { app.buttons["card-edit-save"] }
    private var closeButton: XCUIElement { app.navigationBars["Edit Card"].buttons["Cancel"] }

    private func openEditor() {
        let edit = app.buttons["card-detail-edit"]
        XCTAssertTrue(edit.waitUntil("hittable == true", timeout: 5))
        edit.tap()
        XCTAssertTrue(saveButton.waitUntil("hittable == true", timeout: 5))
        XCTAssertEqual(saveButton.label, "Save")
    }

    private func switchFoil() {
        // The artwork can leave Options below the screen, and the list only creates the switch once it is near.
        app.collectionViews.firstMatch.swipeUp()
        let foil = app.switches["card-edit-foil"]
        XCTAssertTrue(foil.appears(within: 5))
        XCTAssertTrue(foil.isHittable)
        XCTAssertEqual(foil.value as? String, "0")
        // SwiftUI exposes the whole row as a switch; its center is outside the thumb.
        foil.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(foil.waitUntil("value == '1'", timeout: 5))
    }

    private func discardAFinishChange() {
        openEditor()
        switchFoil()
        closeButton.tap()
        XCTAssertTrue(app.buttons["Discard Changes"].appears(within: 5))
        app.buttons["Discard Changes"].tap()
        XCTAssertTrue(saveButton.disappears(within: 5))
        assertFinish("Non-foil")
    }

    private func swipeSheetDown(_ title: String) {
        let bar = app.navigationBars[title].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        bar.press(forDuration: 0.05, thenDragTo: bar.withOffset(CGVector(dx: 0, dy: 600)))
    }

    private func keepEditing(discard: XCUIElement? = nil) {
        let keep = app.buttons["Keep Editing"]
        if keep.exists {
            keep.tap()
        } else {
            // A question shown as a popover has no cancel button; tapping outside it answers the same.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        }
        XCTAssertTrue((discard ?? app.buttons["Discard Changes"]).disappears(within: 5))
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
        let row = app.cells.element(boundBy: 2) // The first card that is not a foil.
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
                      "The detail page must show the price from the local list")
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
