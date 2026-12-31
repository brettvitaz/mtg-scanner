import UIKit
import XCTest

@MainActor
final class CaptureControlsTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    func testFiveTabsZoomPauseExplicitResumeAndSameTabReselect() {
        launch("capture-station-ready")
        for title in ["Table", "Station", "Results", "Library", "Settings"] {
            XCTAssertTrue(app.tabBars.buttons[title].exists)
        }
        assertStatus("Ready")
        app.tabBars.buttons["Station"].tap()
        assertStatus("Ready", afterSettling: true)
        XCTAssertEqual(app.sheets.count, 0)
        let zoom = app.buttons["capture-zoom-1"]
        for anchor in 1...3 { XCTAssertTrue(app.buttons["capture-zoom-\(anchor)"].exists) }
        screenshot("inline-zoom-running")
        zoom.tap()
        assertStatus("Ready", afterSettling: true)
        assertZoom(1, "1.5×", afterSettling: true)
        XCTAssertTrue(app.images["Last captured card"].exists)
        zoom.tap()
        assertZoom(1, "1×", afterSettling: true)
        // The control shows the chosen zoom at once, but a tap before the camera gets there starts over.
        for anchor in [2, 3, 1] {
            app.buttons["capture-zoom-\(anchor)"].tap()
            assertZoom(anchor, "\(anchor)×", afterSettling: true)
            app.buttons["capture-zoom-\(anchor)"].tap()
            assertZoom(anchor, "\(anchor).5×", afterSettling: true)
            app.buttons["capture-zoom-\(anchor)"].tap()
            assertZoom(anchor, "\(anchor)×", afterSettling: true)
        }
        XCTAssertEqual(app.buttons["station-start-stop"].label, "Stop Station")
        app.tabBars.buttons["Results"].tap()
        app.tabBars.buttons["Table"].tap()
        XCTAssertEqual(app.buttons["capture-zoom-1"].value as? String, "1×")
        app.tabBars.buttons["Station"].tap()
        assertStatus("Stopped", afterSettling: true)
        XCTAssertEqual(app.buttons["capture-zoom-1"].value as? String, "1×")
        screenshot("capture-navigation")
    }

    func testSecondaryActionGeometryIsFixedAcrossModesAndStationStates() {
        launch("capture-table-binder")
        let reference = app.buttons["Choose photo"].frame
        let shutter = app.buttons["capture-shutter"].frame
        let zoom = app.buttons["capture-zoom-1"].frame
        let navigation = app.tabBars.firstMatch.frame
        print("Capture spacing: zoom/shutter=\(shutter.minY - zoom.maxY), " +
              "shutter/tab=\(navigation.minY - shutter.maxY)")
        XCTAssertEqual(shutter.minY - zoom.maxY, 24, accuracy: 1)
        XCTAssertEqual(navigation.minY - shutter.maxY, 24, accuracy: 1)
        app.terminate()
        for state in ["ready", "settling", "capturing", "stopped", "paused"] {
            launch("capture-station-\(state)")
            let action = app.buttons["station-start-stop"].frame
            XCTAssertEqual(action.midX, reference.midX, accuracy: 1)
            XCTAssertEqual(action.midY, reference.midY, accuracy: 1)
            XCTAssertEqual(action.width, reference.width, accuracy: 1)
            XCTAssertEqual(action.height, reference.height, accuracy: 1)
            XCTAssertEqual(app.buttons["capture-shutter"].frame.midX, shutter.midX, accuracy: 1)
            XCTAssertEqual(app.buttons["capture-shutter"].frame.midY, shutter.midY, accuracy: 1)
            screenshot("fixed-action-\(state)")
            app.terminate()
        }
    }

    func testTableZoomIsRestoredAfterAStationRoundTrip() {
        launch("capture-table-binder")
        assertZoom(1, "1.5×")
        app.tabBars.buttons["Station"].tap()
        app.tabBars.buttons["Table"].tap()
        assertZoom(1, "1.5×", afterSettling: true)
        screenshot("table-half-step-after-mode-return")
        app.buttons["capture-zoom-1"].tap()
        assertZoom(1, "1×", afterSettling: true)
        screenshot("table-base-after-restored-zoom-tap")
    }

    func testThresholdFixturesKeepTheActiveValueOnTheShutterAxis() {
        for (route, anchor, value) in [("low", 1, "1.9×"), ("edge", 1, "1.9×"),
                                       ("high", 2, "2.1×"), ("upper", 3, "3.2×")] {
            launch("capture-zoom-pinch-\(route)")
            assertStatus("Ready")
            assertZoom(anchor, value)
            XCTAssertTrue(app.tabBars.buttons["Station"].isSelected)
            let active = app.buttons["capture-zoom-\(anchor)"]
            let shutter = app.buttons["capture-shutter"]
            XCTAssertEqual(active.frame.midX, shutter.frame.midX, accuracy: 1)
            for family in 1...3 {
                let button = app.buttons["capture-zoom-\(family)"]
                // Frames can come back a rounding error short, such as 43.99999.
                XCTAssertGreaterThanOrEqual(button.frame.width, 43.99)
                XCTAssertGreaterThanOrEqual(button.frame.height, 43.99)
            }
            app.tabBars.buttons["Station"].tap()
            assertZoom(anchor, value, afterSettling: true)
            screenshot("zoom-pinch-\(route)")
            active.tap()
            assertZoom(anchor, "\(anchor)×", afterSettling: true)
            app.terminate()
        }
    }

    func testMotionLocksCaptureAndStartButAllowsRetargeting() {
        launch("capture-station-zoom-transition")
        assertStatus("Paused", afterSettling: true)
        assertZoom(1, "1.5×")
        XCTAssertFalse(app.buttons["capture-shutter"].isEnabled)
        XCTAssertTrue(app.buttons["station-start-stop"].isEnabled)
        XCTAssertEqual(app.buttons["station-start-stop"].label, "Stop Station")
        screenshot("station-zoom-transition-locked")
        app.buttons["capture-zoom-2"].tap()
        assertZoom(2, "2×", afterSettling: true)
        XCTAssertTrue(app.buttons["station-start-stop"].isEnabled)
        XCTAssertTrue(app.buttons["capture-shutter"].isEnabled)
        assertStatus("Ready")
        XCTAssertEqual(app.buttons["station-start-stop"].label, "Stop Station")
        screenshot("post-zoom-ready-blue-station")
        app.tabBars.buttons["Table"].tap()
        screenshot("table-selected-blue")
    }

    func testNativePinchCrossesFamiliesAndCanReturnToBase() {
        launch("capture-zoom-open")
        assertZoom(1, "1.5×")
        app.images["capture-fixture-pinch-target"].pinch(withScale: 1.6, velocity: 1)
        let family = app.buttons["capture-zoom-3"]
        XCTAssertTrue(family.waitUntil("selected == true", timeout: 5), app.debugDescription)
        screenshot("native-pinch-above-three")
        family.tap()
        assertZoom(3, "3×", afterSettling: true)
        app.images["capture-fixture-pinch-target"].pinch(withScale: 0.5, velocity: -1)
        let low = app.buttons["capture-zoom-1"]
        XCTAssertTrue(low.waitUntil("selected == true", timeout: 5), app.debugDescription)
        screenshot("native-pinch-reverse")
    }

    func testTorchHoldPresetRelativeDragCloseAndRestore() {
        launch("capture-table-binder")
        let torch = app.buttons["capture-torch"]
        XCTAssertTrue(torch.waitForExistence(timeout: 5))
        torch.press(forDuration: 0.7)
        let bar = app.otherElements["torch-brightness-bar"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), app.debugDescription)
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        assertPercentage("25%")
        let start = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        let end = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.63, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        assertPercentage("48%")
        screenshot("brightness-relative-48")
        app.buttons["Close"].tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 3))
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
            app.terminate()
        }
    }

    func testRecognitionPreferencePreservesThumbnail() {
        launch("capture-recognition-foil")
        let notification = app.otherElements.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "capture-recognition-notice-")
        ).firstMatch
        XCTAssertTrue(notification.waitForExistence(timeout: 5))
        screenshot("recognition-foil")
        app.terminate()
        launch("capture-recognition-disabled")
        XCTAssertFalse(notification.exists)
        XCTAssertTrue(app.images["Last captured card"].exists)
        screenshot("recognition-disabled")
    }

    func testCaptureAndRecognitionErrorsExposeDistinctRetryControls() {
        launch("capture-station-error")
        let captureRetry = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Capture failed.")
        ).firstMatch
        XCTAssertTrue(captureRetry.waitForExistence(timeout: 5))
        let failures = app.buttons["capture-recognition-queue"]
        XCTAssertTrue(failures.waitForExistence(timeout: 5))
        let problem = app.descendants(matching: .any)["capture-recognition-problem"].firstMatch
        XCTAssertTrue(problem.waitForExistence(timeout: 5), "The screen says why recognition failed")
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
        XCTAssertTrue(failures.waitForExistence(timeout: 5))
        failures.tap()
        app.buttons["Dismiss failures"].tap()
        XCTAssertTrue(failures.waitForNonExistence(timeout: 5))
        XCTAssertFalse(problem.exists)
        XCTAssertTrue(captureRetry.exists)
        screenshot("capture-and-recognition-errors")
    }

    func testThreeNoticesDoNotMoveQueueOrCaptureControlsAndCancellationIsExplicit() {
        launch("capture-recognition-processing")
        let queue = app.buttons["capture-recognition-queue"]
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, "3 pending, 0 failed")
        let queueFrame = queue.frame
        let shutterFrame = app.buttons["capture-shutter"].frame
        screenshot("recognition-processing")
        app.terminate()
        launch("capture-recognition-stack")
        let notices = app.otherElements.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "capture-recognition-notice-")
        )
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        XCTAssertEqual(notices.count, 3)
        XCTAssertFalse(app.buttons["Dismiss"].exists)
        XCTAssertFalse(app.buttons["Cancel recognition"].exists)
        XCTAssertEqual(queue.frame.midX, queueFrame.midX, accuracy: 1)
        XCTAssertEqual(queue.frame.midY, queueFrame.midY, accuracy: 1)
        XCTAssertEqual(app.buttons["capture-shutter"].frame.midY, shutterFrame.midY, accuracy: 1)
        XCTAssertLessThan(queue.frame.maxX, app.buttons["capture-shutter"].frame.minX)
        screenshot("recognition-three-notices")
        queue.tap()
        XCTAssertTrue(app.buttons["Cancel pending recognition"].waitForExistence(timeout: 3))
        screenshot("recognition-queue-actions")
        app.buttons["Cancel pending recognition"].tap()
        XCTAssertTrue(queue.waitForNonExistence(timeout: 5))
        XCTAssertEqual(notices.count, 3)
        XCTAssertEqual(app.buttons["capture-shutter"].frame.midY, shutterFrame.midY, accuracy: 1)
    }

    func testTabletOrientationKeepsControlsOnTheShutterAxis() throws {
        launch("capture-zoom-pinch-high")
        guard app.frame.width >= 700 else { throw XCTSkip("iPad orientation matrix runs on an iPad destination") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft, .landscapeRight] {
            XCUIDevice.shared.orientation = orientation
            let landscape = orientation != .portrait
            XCTAssertTrue(waitUntil(timeout: 5) { (app.frame.width > app.frame.height) == landscape })
            // The window has its new size before the turn ends, and a tap during the turn misses the button.
            settle()
            // Real actions wait for native idleness and prove the rotated controls are usable.
            app.buttons["capture-zoom-1"].tap()
            assertZoom(1, "1×", afterSettling: true)
            app.buttons["capture-zoom-2"].tap()
            assertZoom(2, "2×", afterSettling: true)
            assertStatus("Ready")
            XCTAssertEqual(app.buttons["capture-zoom-2"].frame.midX,
                           app.buttons["capture-shutter"].frame.midX, accuracy: 1)
            screenshot("tablet-orientation-\(orientation.rawValue)")
        }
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
            XCTAssertTrue(preview.waitForExistence(timeout: 10))
            XCTAssertTrue(preview.waitUntil("value == 'Live'", timeout: 5))
            XCTAssertTrue(preview.isHittable)
        }
#endif
    }

    private func launch(_ route: String) {
        app.launchArguments = ["-UI_PREVIEW_ROUTE", route]
        app.launch()
    }

    /// Pass `afterSettling` after a tap on a zoom button, because the control shows the chosen zoom before the camera
    /// gets there. Pass it too when the value was already on screen, so that a wrong late change is caught.
    private func assertZoom(_ family: Int, _ value: String, afterSettling: Bool = false) {
        if afterSettling { settle() }
        let control = app.buttons["capture-zoom-\(family)"]
        // A button that isn't the current zoom always shows its own whole number.
        XCTAssertTrue(control.waitUntil("selected == true AND value == %@", value, timeout: 5), app.debugDescription)
    }

    /// Pass `afterSettling` when the status was already on screen, so that a wrong late change is caught.
    private func assertStatus(_ value: String, afterSettling: Bool = false) {
        if afterSettling { settle() }
        let status = app.descendants(matching: .any)["station-status"]
        XCTAssertTrue(status.waitUntil("value == %@", value, timeout: 5), app.debugDescription)
    }

    private func assertPercentage(_ value: String) {
        let bar = app.otherElements["torch-brightness-bar"]
        let expected = value.replacingOccurrences(of: "%", with: " percent")
        XCTAssertTrue(bar.waitUntil("value == %@", expected, timeout: 3), app.debugDescription)
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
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
        XCTAssertTrue(problem.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["capture-recognition-queue"].exists, "There is no menu to dismiss it from")
        let dismiss = app.buttons["capture-recognition-problem-dismiss"]
        XCTAssertGreaterThanOrEqual(dismiss.frame.width, 44)
        XCTAssertGreaterThanOrEqual(dismiss.frame.height, 44)
        screenshot("on-device-problem")
        dismiss.tap()
        XCTAssertTrue(problem.waitForNonExistence(timeout: 5))
        XCTAssertFalse(dismiss.exists)
        screenshot("on-device-problem-dismissed")
    }
}
