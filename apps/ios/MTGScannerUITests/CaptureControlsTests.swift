import XCTest

@MainActor
final class CaptureControlsTests: CaptureTestCase {
    func testSecondaryActionGeometryIsFixedAcrossModesAndStationStates() {
        launch("capture-table-binder")
        let reference = settledFrame(app.buttons["Choose photo"])
        let shutter = settledFrame(app.buttons["capture-shutter"])
        let zoom = settledFrame(app.buttons["capture-zoom-1"])
        let navigation = app.tabBars.firstMatch.frame
        print("Capture spacing: zoom/shutter=\(shutter.minY - zoom.maxY), " +
              "shutter/tab=\(navigation.minY - shutter.maxY)")
        XCTAssertEqual(shutter.minY - zoom.maxY, 24, accuracy: 1)
        XCTAssertEqual(navigation.minY - shutter.maxY, 24, accuracy: 1)
        for state in ["ready", "settling", "capturing", "stopped", "paused"] {
            launch("capture-station-\(state)")
            let action = settledFrame(app.buttons["station-start-stop"])
            XCTAssertEqual(action.midX, reference.midX, accuracy: 1)
            XCTAssertEqual(action.midY, reference.midY, accuracy: 1)
            XCTAssertEqual(action.width, reference.width, accuracy: 1)
            XCTAssertEqual(action.height, reference.height, accuracy: 1)
            XCTAssertEqual(app.buttons["capture-shutter"].frame.midX, shutter.midX, accuracy: 1)
            XCTAssertEqual(app.buttons["capture-shutter"].frame.midY, shutter.midY, accuracy: 1)
            screenshot("fixed-action-\(state)")
        }
    }

    func testTorchHoldPresetRelativeDragCloseAndRestore() {
        launch("capture-table-binder")
        let torch = app.buttons["capture-torch"]
        XCTAssertTrue(torch.appears(within: 5))
        torch.press(forDuration: 0.7)
        let bar = app.otherElements["torch-brightness-bar"]
        XCTAssertTrue(bar.appears(within: 5), app.debugDescription)
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        assertPercentage("25%")
        let start = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        let end = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.63, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        assertPercentage("48%")
        screenshot("brightness-relative-48")
        app.buttons["Close"].tap()
        XCTAssertTrue(bar.disappears(within: 3))
        torch.tap()
        XCTAssertEqual(torch.value as? String, "Off")
        torch.tap()
        XCTAssertEqual(torch.value as? String, "On at 48 percent")
    }

    func testStationFixturesSurviveAppearanceAndSelectedTabReselect() {
        for (suffix, expected) in [("ready", "Ready"), ("settling", "Settling"), ("capturing", "Capturing"),
                                   ("stopped", "Stopped"), ("error", "Paused"), ("paused", "Paused")] {
            launch("capture-station-\(suffix)")
            assertStatus(expected)
            XCTAssertTrue(app.tabBars.buttons["Station"].isSelected)
            app.tabBars.buttons["Station"].tap()
            assertStatus(expected, afterSettling: true)
            screenshot("station-\(suffix)")
        }
    }

    func testRecognitionPreferencePreservesThumbnail() {
        launch("capture-recognition-foil")
        let notification = app.otherElements.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "capture-recognition-notice-")
        ).firstMatch
        XCTAssertTrue(notification.appears(within: 5))
        screenshot("recognition-foil")
        launch("capture-recognition-disabled")
        XCTAssertTrue(app.images["Last captured card"].appears(within: 5))
        // The card is recognized after its thumbnail appears, so give a wrong notice time to show.
        settle()
        XCTAssertFalse(notification.exists)
        screenshot("recognition-disabled")
    }

    func testCaptureAndRecognitionErrorsExposeDistinctRetryControls() {
        launch("capture-station-error")
        let captureRetry = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Capture failed.")
        ).firstMatch
        XCTAssertTrue(captureRetry.appears(within: 5))
        let failures = app.buttons["capture-recognition-queue"]
        XCTAssertTrue(failures.appears(within: 5))
        let problem = app.descendants(matching: .any)["capture-recognition-problem"].firstMatch
        XCTAssertTrue(problem.appears(within: 5), "The screen says why recognition failed")
        XCTAssertFalse(app.buttons["capture-recognition-problem-dismiss"].exists, "The menu offers Retry as well")
        screenshot("recognition-problem")
        failures.tap()
        for action in ["Retry failed", "Dismiss failures"] { XCTAssertTrue(app.buttons[action].exists) }
        if app.buttons["Cancel"].exists {
            app.buttons["Cancel"].tap()
        } else {
            // Native popover presentation dismisses by tapping outside on iOS 26/iPad.
            app.images["capture-fixture-pinch-target"].tap()
        }
        failures.tap()
        app.buttons["Retry failed"].tap()
        XCTAssertTrue(failures.appears(within: 5))
        failures.tap()
        app.buttons["Dismiss failures"].tap()
        XCTAssertTrue(failures.disappears(within: 5))
        XCTAssertFalse(problem.exists)
        XCTAssertTrue(captureRetry.exists)
        screenshot("capture-and-recognition-errors")
    }

    func testThreeNoticesDoNotMoveQueueOrCaptureControlsAndCancellationIsExplicit() {
        launch("capture-recognition-processing")
        let queue = app.buttons["capture-recognition-queue"]
        XCTAssertTrue(queue.appears(within: 5))
        XCTAssertEqual(queue.value as? String, "3 pending, 0 failed")
        let queueFrame = settledFrame(queue)
        let shutterFrame = settledFrame(app.buttons["capture-shutter"])
        screenshot("recognition-processing")
        launch("capture-recognition-stack")
        let notices = app.otherElements.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "capture-recognition-notice-")
        )
        XCTAssertTrue(queue.appears(within: 5))
        XCTAssertEqual(notices.count, 3)
        XCTAssertFalse(app.buttons["Dismiss"].exists)
        XCTAssertFalse(app.buttons["Cancel recognition"].exists)
        let stackedQueue = settledFrame(queue)
        XCTAssertEqual(stackedQueue.midX, queueFrame.midX, accuracy: 1)
        XCTAssertEqual(stackedQueue.midY, queueFrame.midY, accuracy: 1)
        XCTAssertEqual(app.buttons["capture-shutter"].frame.midY, shutterFrame.midY, accuracy: 1)
        XCTAssertLessThan(queue.frame.maxX, app.buttons["capture-shutter"].frame.minX)
        screenshot("recognition-three-notices")
        queue.tap()
        XCTAssertTrue(app.buttons["Cancel pending recognition"].appears(within: 3))
        screenshot("recognition-queue-actions")
        app.buttons["Cancel pending recognition"].tap()
        XCTAssertTrue(queue.disappears(within: 5))
        XCTAssertEqual(notices.count, 3)
        XCTAssertEqual(app.buttons["capture-shutter"].frame.midY, shutterFrame.midY, accuracy: 1)
    }

    func testLiveCameraRemainsConnectedAcrossCaptureModes() throws {
#if targetEnvironment(simulator)
        throw XCTSkip("Real preview verification requires a physical camera")
#else
        app.launchArguments = ["-UI_TEST_LIVE_CAMERA", "YES"]
        app.launch()
        let preview = app.otherElements["camera-live-preview"]
        for mode in ["Table", "Station", "Table", "Station", "Table"] {
            if app.alerts.buttons["OK"].exists { app.alerts.buttons["OK"].tap() }
            app.tabBars.buttons[mode].tap()
            XCTAssertTrue(preview.appears(within: 10))
            let live = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Live'"), object: preview)
            XCTAssertEqual(XCTWaiter.wait(for: [live], timeout: 5), .completed)
            XCTAssertTrue(preview.isHittable)
        }
#endif
    }
}

extension CaptureControlsTests {
    func testPreparingStationKeepsStopAndManualCaptureAvailable() {
        launch("capture-station-preparing")
        assertStatus("Preparing")
        XCTAssertTrue(app.buttons["capture-shutter"].isEnabled)
        XCTAssertEqual(app.buttons["station-start-stop"].label, "Stop Station")
        screenshot("station-learning-before-ready")
        app.buttons["station-start-stop"].tap()
        assertStatus("Stopped")
    }

    func testAllFiveTabsUseSharedSelectedAccent() {
        launch("capture-table-binder")
        for title in ["Table", "Station", "Results", "Library", "Settings"] {
            let tab = app.tabBars.buttons[title]
            tab.tap()
            XCTAssertTrue(tab.isSelected)
            screenshot("selected-tab-\(title.lowercased())")
        }
    }
}

// MARK: - Scene lifecycle workflow
extension CaptureControlsTests {
    func testForegroundStationRetainsStartedActivityAndControls() {
        launch("capture-station-ready")
        assertStatus("Ready")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        // This route supplies readiness; hosted lifecycle tests require eight actual new samples.
        assertStatus("Ready", afterSettling: true)
        XCTAssertEqual(app.buttons["station-start-stop"].label, "Stop Station")
        XCTAssertTrue(app.buttons["capture-shutter"].isEnabled)
        screenshot("station-foreground-active")
    }

}

// MARK: - Recognition problems

extension CaptureControlsTests {
    func testAnOnDeviceProblemIsDismissedFromItsMessage() {
        launch("capture-recognition-problem")
        let problem = app.descendants(matching: .any)["capture-recognition-problem"].firstMatch
        XCTAssertTrue(problem.appears(within: 5))
        XCTAssertFalse(app.buttons["capture-recognition-queue"].exists, "There is no menu to dismiss it from")
        let dismiss = app.buttons["capture-recognition-problem-dismiss"]
        XCTAssertGreaterThanOrEqual(dismiss.frame.width, 44)
        XCTAssertGreaterThanOrEqual(dismiss.frame.height, 44)
        screenshot("on-device-problem")
        dismiss.tap()
        XCTAssertTrue(problem.disappears(within: 5))
        XCTAssertFalse(dismiss.exists)
        screenshot("on-device-problem-dismissed")
    }
}
