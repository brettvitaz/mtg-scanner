import XCTest

/// What the Table and Station screen tests share.
@MainActor
class CaptureTestCase: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    func launch(_ route: String) {
        showFixture(route, in: app)
    }

    /// Pass `afterSettling` when the value was already on screen, so that a wrong late change is caught, or
    /// when the next step needs the zoom to have finished.
    func assertZoom(_ family: Int, _ value: String, afterSettling: Bool = false) {
        if afterSettling { settle() }
        let control = app.buttons["capture-zoom-\(family)"]
        XCTAssertTrue(control.waitUntil("value == %@", value, timeout: 5), app.debugDescription)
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
