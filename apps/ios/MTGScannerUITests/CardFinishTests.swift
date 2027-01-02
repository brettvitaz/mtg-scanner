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
        swipeEditorDown()
        XCTAssertTrue(saveButton.disappears(within: 5), "Nothing changed, so the editor closes without asking")

        openEditor()
        switchFoil()
        swipeEditorDown()
        XCTAssertTrue(app.buttons["Discard Changes"].appears(within: 5))
        capture("discard-question-swipe")
        keepEditing()
        swipeEditorDown()
        app.buttons["Discard Changes"].tap()
        XCTAssertTrue(saveButton.disappears(within: 5))
        assertFinish("Non-foil")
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
        app.collectionViews.firstMatch.swipeUp()
        let foil = app.switches["card-edit-foil"]
        XCTAssertTrue(foil.appears(within: 5))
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

    private func swipeEditorDown() {
        let bar = app.navigationBars["Edit Card"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        bar.press(forDuration: 0.05, thenDragTo: bar.withOffset(CGVector(dx: 0, dy: 600)))
    }

    private func keepEditing() {
        let keep = app.buttons["Keep Editing"]
        if keep.exists {
            keep.tap()
        } else {
            // A question shown as a popover has no cancel button; tapping outside it answers the same.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        }
        XCTAssertTrue(app.buttons["Discard Changes"].disappears(within: 5))
        XCTAssertTrue(saveButton.exists)
    }

    func testOfflineStationToggleStartsOffAndPersistsAfterRelaunch() {
        closeAppAtEnd()
        addTeardownBlock { @MainActor [app, runID] in
            app.terminate()
            app.launchEnvironment["UI_TEST_RUN_ID"] = runID
            app.launchEnvironment["UI_TEST_MODE"] = "cleanup"
            app.launch()
            XCTAssertTrue(app.staticTexts["ui-test-cleanup"].appears(within: 10))
        }
        launch(mode: "fresh")
        let toggle = openOfflineRecognitionToggle()
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(toggle.waitUntil("value == '1'", timeout: 5))
        capture("offline-station-recognition-opt-in")

        app.terminate()
        launch(mode: "resume")
        XCTAssertEqual(openOfflineRecognitionToggle().value as? String, "1")
        capture("offline-station-recognition-relaunched")
    }

    private func openOfflineRecognitionToggle() -> XCUIElement {
        let settings = app.buttons["ui-test-settings"]
        XCTAssertTrue(settings.appears(within: 10))
        settings.tap()
        let toggle = app.switches["debug-offline-station-recognition"]
        // A switch is hittable with only its top edge on screen, where taps would miss it.
        let window = app.windows.firstMatch.frame
        for _ in 0..<8 where !toggle.isOnScreen || !window.contains(toggle.frame) {
            // Drag in the margin: a slider under the finger would keep the page from scrolling.
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.35))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(toggle.isHittable)
        XCTAssertTrue(window.contains(toggle.frame), "The whole switch must be on screen")
        return toggle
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
