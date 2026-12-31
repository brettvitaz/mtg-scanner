import XCTest

@MainActor
final class CardFinishTests: XCTestCase {
    private let app = XCUIApplication()
    private let runID = UUID().uuidString

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testEditFinishPersistsAfterRelaunch() {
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
            XCTAssertTrue(app.staticTexts["ui-test-cleanup"].waitForExistence(timeout: 10))
            app.terminate()
        }
        launch(mode: "fresh")
        openSavedCard()
        assertFinish("Non-foil")
        capture("initial-detail")

        app.buttons["card-detail-edit"].tap()
        XCTAssertTrue(app.buttons["card-edit-save"].waitForExistence(timeout: 5))
        // The artwork can leave Options below the screen, and the list only creates the switch once it is near.
        app.collectionViews.firstMatch.swipeUp()
        let foil = app.switches["card-edit-foil"]
        XCTAssertTrue(foil.waitForExistence(timeout: 5))
        XCTAssertTrue(foil.isHittable)
        XCTAssertEqual(foil.value as? String, "0")
        // SwiftUI exposes the whole row as a switch; its center is outside the thumb.
        foil.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: foil)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
        capture("editor")
        app.buttons["card-edit-save"].tap()
        XCTAssertTrue(foil.waitForNonExistence(timeout: 5), "Save must dismiss the editor")
        assertFinish("Foil")
        capture("saved-detail")

        app.terminate()
        launch(mode: "resume")
        openSavedCard()
        assertFinish("Foil")
        capture("relaunched-detail")
    }

    func testOfflineStationToggleStartsOffAndPersistsAfterRelaunch() {
        addTeardownBlock { @MainActor [app, runID] in
            app.terminate()
            app.launchEnvironment["UI_TEST_RUN_ID"] = runID
            app.launchEnvironment["UI_TEST_MODE"] = "cleanup"
            app.launch()
            XCTAssertTrue(app.staticTexts["ui-test-cleanup"].waitForExistence(timeout: 10))
            app.terminate()
        }
        launch(mode: "fresh")
        let toggle = openOfflineRecognitionToggle()
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
        capture("offline-station-recognition-opt-in")

        app.terminate()
        launch(mode: "resume")
        XCTAssertEqual(openOfflineRecognitionToggle().value as? String, "1")
        capture("offline-station-recognition-relaunched")
    }

    private func openOfflineRecognitionToggle() -> XCUIElement {
        let settings = app.buttons["ui-test-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let toggle = app.switches["debug-offline-station-recognition"]
        // A switch is hittable with only its top edge on screen, where taps would miss it.
        let window = app.windows.firstMatch.frame
        for _ in 0..<8 where !toggle.isHittable || !window.contains(toggle.frame) {
            // Drag in the margin: a slider under the finger would keep the page from scrolling.
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.35))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(toggle.isHittable)
        XCTAssertTrue(window.contains(toggle.frame), "The whole switch must be on screen")
        return toggle
    }

    private func launch(mode: String) {
        app.launchEnvironment["UI_TEST_RUN_ID"] = runID
        app.launchEnvironment["UI_TEST_MODE"] = mode
        app.launch()
    }

    private func openSavedCard() {
        let card = app.buttons["ui-test-saved-card"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        XCTAssertTrue(app.buttons["card-detail-edit"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Card Kingdom Prices"].waitForExistence(timeout: 5),
                      "The production price request must receive the offline fixture")
    }

    private func assertFinish(_ expected: String) {
        let finish = app.otherElements["card-detail-finish"]
        let predicate = NSPredicate(format: "value == %@", expected)
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: finish)], timeout: 5)
        XCTAssertEqual(result, .completed, "Expected saved finish \(expected); found \(finish.debugDescription)")
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
