import UIKit
import XCTest

@MainActor
final class CaptureZoomTests: CaptureTestCase {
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
        XCTAssertTrue(app.images["Last captured card"].appears(within: 5))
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
}
