import XCTest

/// What the Table and Station screen tests share.
@MainActor
class CaptureTestCase: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    func launch(_ route: String) {
        showFixture(route, in: app)
    }

    /// The element's frame once two looks agree. Right after a route appears, controls can still be moving.
    func settledFrame(_ element: XCUIElement) -> CGRect {
        var last = CGRect.null
        let settled = waitUntil(timeout: 5, interval: 0.1) {
            let frame = element.frame
            defer { last = frame }
            return frame == last
        }
        XCTAssertTrue(settled, "\(element) kept moving")
        return last
    }

    /// Pass `afterSettling` after a tap on a zoom button, because the control shows the chosen zoom before the camera
    /// gets there. Pass it too when the value was already on screen, so that a wrong late change is caught.
    func assertZoom(_ family: Int, _ value: String, afterSettling: Bool = false) {
        if afterSettling { settle() }
        let control = app.buttons["capture-zoom-\(family)"]
        // A button that isn't the current zoom always shows its own whole number.
        XCTAssertTrue(control.waitUntil("selected == true AND value == %@", value, timeout: 5), app.debugDescription)
    }

    /// Pass `afterSettling` when the status was already on screen, so that a wrong late change is caught.
    func assertStatus(_ value: String, afterSettling: Bool = false) {
        if afterSettling { settle() }
        let status = app.descendants(matching: .any)["station-status"]
        XCTAssertTrue(status.waitUntil("value == %@", value, timeout: 5), app.debugDescription)
    }

    func assertPercentage(_ value: String) {
        let bar = app.otherElements["torch-brightness-bar"]
        let expected = value.replacingOccurrences(of: "%", with: " percent")
        XCTAssertTrue(bar.waitUntil("value == %@", expected, timeout: 3), app.debugDescription)
    }

    func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
