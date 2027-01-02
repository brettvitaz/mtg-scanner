import XCTest

@MainActor
final class VerifyModeTests: XCTestCase {
    func testAcceptRejectAndFindRejectedCards() {
        let app = launchResults()
        defer { app.terminate() }
        openVerify(in: app)
        XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        attachScreenshot(of: app, named: "verify-first-card")

        app.buttons["verify-accept"].tap()
        XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 5))
        app.buttons["verify-undo"].tap()
        XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.images["Accepted"].exists, "Undo takes the decision back")
        app.buttons["verify-reject"].tap()
        XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 5))
        app.buttons["verify-accept"].tap()

        let rejectedPass = app.buttons["verify-rejected-pass"]
        XCTAssertTrue(rejectedPass.waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "verify-summary")
        rejectedPass.tap()
        XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["Rejected"].exists)
    }

    func testSwipingDecidesWithoutLeavingThePage() {
        let app = launchResults()
        defer { app.terminate() }
        openVerify(in: app)
        let picture = app.images["Recognized card"]
        XCTAssertTrue(picture.waitForExistence(timeout: 5))
        picture.swipeRight()
        XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 5))
        app.buttons["verify-undo"].tap()
        XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.images["Accepted"].exists, "Undo takes the decision back")
        picture.swipeLeft()
        XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 5))
        app.buttons["verify-undo"].tap()
        XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.images["Rejected"].exists, "Undo takes the decision back")
    }

    func testSwipingBesideThePictureDecidesToo() {
        let app = launchResults()
        defer { app.terminate() }
        openVerify(in: app)
        XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 5))
        let bar = app.buttons["verify-accept"].frame
        let page = app.frame
        // Over the buttons and prices, between them and the picture, and at the bottom of the screen.
        for height in [bar.midY, bar.minY - 12, page.maxY - 30] {
            swipe(in: app, from: CGPoint(x: 110, y: height), by: CGVector(dx: 230, dy: 0))
            XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 5), "Swiped at \(height)")
            app.buttons["verify-undo"].tap()
            XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 5))
        }
        swipe(in: app, from: CGPoint(x: page.midX, y: bar.midY), by: CGVector(dx: 0, dy: -300))
        XCTAssertFalse(app.navigationBars["2 of 2"].waitForExistence(timeout: 2), "Only the picture can be thrown away")
        XCTAssertTrue(app.navigationBars["1 of 2"].exists)
    }

    func testATapInResultsVerifiesThatCard() {
        let app = launchResults()
        defer { app.terminate() }
        app.staticTexts["Counterspell"].tap()
        XCTAssertTrue(app.navigationBars["1 of 1"].waitForExistence(timeout: 5))
        XCTAssertTrue(name("Counterspell", in: app).exists)

        app.buttons["verify-details"].tap()
        XCTAssertTrue(app.buttons["card-detail-edit"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Counterspell"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["1 of 1"].waitForExistence(timeout: 5))
        XCTAssertTrue(name("Counterspell", in: app).exists)
        XCTAssertFalse(app.images["Accepted"].exists, "Looking decides nothing")
        attachScreenshot(of: app, named: "verify-after-tap")
    }

    func testAHeldRowShowsDetails() {
        let app = launchResults()
        defer { app.terminate() }
        app.staticTexts["Counterspell"].press(forDuration: 1.2)
        let details = app.buttons["Show Details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        details.tap()
        XCTAssertTrue(app.buttons["card-detail-edit"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Counterspell"].exists)
    }

    func testEtchedCanBeChosenWhereAPrintingIsSoldBothWays() {
        let app = XCUIApplication()
        showFixture("foil-marks", in: app)
        let finish = app.buttons["verify-finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        XCTAssertEqual(finish.value as? String, "Foil")
        finish.tap()
        let etched = app.buttons["Etched foil"]
        XCTAssertTrue(etched.waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "finish-menu")
        etched.tap()
        expectation(for: NSPredicate(format: "value == 'Etched foil'"), evaluatedWith: finish)
        waitForExpectations(timeout: 5)
        attachScreenshot(of: app, named: "finish-etched")
    }

    func testUndoKeepsACorrectedFinish() {
        let app = launchResults()
        defer { app.terminate() }
        app.staticTexts["Counterspell"].tap()
        let foil = app.buttons["verify-foil"]
        XCTAssertTrue(foil.waitForExistence(timeout: 5))
        XCTAssertFalse(foil.isSelected)
        foil.tap()
        XCTAssertTrue(foil.isSelected)
        XCTAssertFalse(app.images["Accepted"].exists, "The printing still has to be decided")
        XCTAssertTrue(name("Counterspell", in: app).exists)
        app.buttons["verify-accept"].tap()
        XCTAssertTrue(app.buttons["verify-undo"].waitForExistence(timeout: 5))
        app.buttons["verify-undo"].tap()
        XCTAssertTrue(foil.waitForExistence(timeout: 5))
        XCTAssertTrue(foil.isSelected, "Undo takes back the decision, not the correction")
    }

    func testDeletingKeepsThePictureSizeAndCanBeUndone() {
        let app = launchResults()
        defer { app.terminate() }
        openVerify(in: app)
        let picture = app.images["Recognized card"]
        XCTAssertTrue(picture.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Retail, $34.99"].exists)
        XCTAssertTrue(app.staticTexts["Buylist, $28.00"].exists)
        let frame = picture.frame
        chooseMore("Delete Card", in: app)
        XCTAssertTrue(name("Counterspell", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(picture.waitForExistence(timeout: 10))
        XCTAssertEqual(picture.frame.midY, frame.midY, accuracy: 1)
        XCTAssertEqual(picture.frame.height, frame.height, accuracy: 8, "Only the picture files' shapes differ")
        attachScreenshot(of: app, named: "verify-deleted")
        app.buttons["verify-undo-delete"].tap()
        XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 5))
        XCTAssertTrue(name("Teferi’s Protection", in: app).exists)
    }

    func testSwipingUpDeletesAndTheArrowUndoesIt() {
        let app = launchResults()
        defer { app.terminate() }
        openVerify(in: app)
        let picture = app.images["Recognized card"]
        XCTAssertTrue(picture.waitForExistence(timeout: 5))
        let start = picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -100)))
        XCTAssertTrue(name("Teferi’s Protection", in: app).exists, "A short swipe keeps the card")
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -300)))
        XCTAssertTrue(name("Counterspell", in: app).waitForExistence(timeout: 5))
        app.buttons["verify-undo"].tap()
        XCTAssertTrue(name("Teferi’s Protection", in: app).waitForExistence(timeout: 5))
    }

    func testClearingMarksMakesEveryCardUnverified() {
        let app = launchResults()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["More options"].waitForExistence(timeout: 5))
        app.buttons["More options"].tap()
        app.buttons["results-clear-marks"].tap()
        XCTAssertTrue(app.alerts.buttons["Clear Marks"].waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "clear-marks")
        app.alerts.buttons["Clear Marks"].tap()
        openVerify(in: app)
        XCTAssertTrue(app.navigationBars["1 of 4"].waitForExistence(timeout: 5))
    }

    func testTheMarkStylePickedInSettingsIsKept() {
        let app = XCUIApplication()
        app.launchArguments = ["-UI_PREVIEW_ROUTE", "settings"]
        app.launch()
        defer { app.terminate() }
        pickMarks("Edge Highlight", in: app)
        app.terminate()
        app.launchArguments = ["-UI_PREVIEW_ROUTE", "verify-results"]
        app.launch()
        XCTAssertTrue(app.buttons["More options"].waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "marks-edge")
        app.terminate()
        app.launchArguments = ["-UI_PREVIEW_ROUTE", "settings"]
        app.launch()
        pickMarks("Earmark", in: app, instead: "Edge Highlight")
    }

    private func pickMarks(_ style: String, in app: XCUIApplication, instead previous: String? = nil) {
        let picker = app.buttons["card-mark-style"]
        for _ in 0..<5 where !picker.isHittable { app.swipeUp() }
        if let previous { XCTAssertTrue(picker.label.contains(previous) || picker.value as? String == previous) }
        attachScreenshot(of: app, named: "marks-setting")
        picker.tap()
        XCTAssertTrue(app.buttons[style].waitForExistence(timeout: 5))
        app.buttons[style].tap()
    }

    func testRowsFollowAChangeToDarkMode() throws {
        // Unlike `defer`, this also runs after a failure, so other tests don't start in dark mode.
        addTeardownBlock { @MainActor in XCUIDevice.shared.appearance = .light }
        XCUIDevice.shared.appearance = .light
        let app = launchResults()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["More options"].waitForExistence(timeout: 5))
        XCUIDevice.shared.appearance = .dark
        // A busy simulator can take seconds to pass the change on to the app.
        XCTAssertTrue(try waitForDark(in: app) { CGPoint(x: $0.frame.midX, y: $0.frame.height * 0.9) },
                      "The page never turned dark, so this says nothing about the rows. A simulator whose appearance "
                          + "was never changed before stays light until it restarts. Restart it and try again.")
        let rowsAreDark = try waitForDark(in: app) { app in
            // The empty space between the name and the prices of the second row.
            let row = app.cells.element(boundBy: 1).frame
            return CGPoint(x: row.midX, y: row.maxY - 6)
        }
        attachScreenshot(of: app, named: "dark-rows")
        XCTAssertTrue(rowsAreDark, "The rows stayed light on a dark page")
    }

    func testAnUncertainCardSaysHowLikelyItIsUntilItIsDecided() {
        let app = launchResults()
        defer { app.terminate() }
        openVerify(in: app)
        let printing = app.buttons["verify-printing"]
        XCTAssertTrue(printing.waitForExistence(timeout: 5))
        let picture = app.images["Recognized card"].frame
        XCTAssertEqual(printing.value as? String ?? "", "")
        app.buttons["verify-accept"].tap()
        XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 5))
        XCTAssertEqual(printing.value as? String, "Printing uncertain, about 60% likely")
        XCTAssertEqual(app.images["Recognized card"].frame.size, picture.size)
        attachScreenshot(of: app, named: "verify-confidence")
        app.buttons["verify-accept"].tap()
        app.buttons["verify-undo"].tap()
        XCTAssertTrue(printing.waitForExistence(timeout: 5))
        XCTAssertEqual(printing.value as? String, "Printing uncertain, about 60% likely",
                       "Undo makes it uncertain again")
        app.buttons["verify-reject"].tap()
        XCTAssertTrue(app.buttons["verify-rejected-pass"].waitForExistence(timeout: 5))
        app.buttons["verify-rejected-pass"].tap()
        XCTAssertTrue(name("Counterspell", in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(printing.value as? String ?? "", "")
    }

    func testShowScanIsAlwaysOneTapAway() {
        let app = launchResults()
        defer { app.terminate() }
        openVerify(in: app)
        let button = app.buttons["verify-show-scan"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertEqual(button.label, "Show Scan")
        button.tap()
        XCTAssertEqual(button.label, "Show Artwork")
        attachScreenshot(of: app, named: "verify-scan")
    }

    func testTappingTheNameChangesTheCard() {
        let app = launchResults()
        defer { app.terminate() }
        openVerify(in: app)
        let title = name("Teferi’s Protection", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        XCTAssertTrue(app.textFields["Card name"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Change Card"].exists)
    }

    func testChangeCardOpensReadyToType() {
        let app = launchResults()
        defer { app.terminate() }
        openVerify(in: app)
        chooseMore("Change Card", in: app)
        let field = app.textFields["Card name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText("Coun")
        XCTAssertEqual(field.value as? String, "Coun")
        attachScreenshot(of: app, named: "verify-change-card")
    }

    private func name(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: "verify-name").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func swipe(in app: XCUIApplication, from start: CGPoint, by distance: CGVector) {
        let origin = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: start.x, dy: start.y))
        origin.press(forDuration: 0, thenDragTo: origin.withOffset(distance),
                     withVelocity: .fast, thenHoldForDuration: 0)
    }

    /// From iOS 27 on, the system makes the menu, with its own identifier and none for the actions in it.
    private func chooseMore(_ action: String, in app: XCUIApplication) {
        let more = NSPredicate(format: "identifier IN {'verify-more', 'OverflowBarButtonItem'}")
        app.navigationBars.buttons.matching(more).firstMatch.tap()
        app.buttons[action].tap()
    }

    private func openVerify(in app: XCUIApplication) {
        app.buttons["More options"].tap()
        let verify = app.buttons["results-verify"]
        XCTAssertTrue(verify.waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "results-menu")
        verify.tap()
    }

    private func launchResults() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UI_PREVIEW_ROUTE", "verify-results"]
        app.launch()
        XCTAssertTrue(app.buttons["More options"].waitForExistence(timeout: 10))
        return app
    }

    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension VerifyModeTests {
    private func waitForDark(in app: XCUIApplication, at spot: (XCUIApplication) -> CGPoint) throws -> Bool {
        let point = spot(app)
        let deadline = Date(timeIntervalSinceNow: 15)
        repeat {
            if try brightness(at: point, in: app) < 0.4 { return true }
        } while Date() < deadline
        return false
    }

    private func brightness(at point: CGPoint, in app: XCUIApplication) throws -> CGFloat {
        let image = try XCTUnwrap(app.screenshot().image.cgImage)
        let scale = CGFloat(image.width) / app.frame.width
        let spot = CGRect(x: point.x * scale, y: point.y * scale, width: 4, height: 4)
        let sample = try XCTUnwrap(image.cropping(to: spot))
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        try XCTUnwrap(context).draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return CGFloat(pixel[0]) / 255
    }
}
