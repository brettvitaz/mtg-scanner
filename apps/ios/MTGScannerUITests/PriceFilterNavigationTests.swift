import UIKit
import XCTest

@MainActor
final class PriceFilterNavigationTests: XCTestCase {
    func testToolbarCommitsNavigatesAndBlocksInvalidCompletion() {
        continueAfterFailure = false
        let app = launch("pricing-filter-editing")
        let minimum = app.textFields["Min Retail"]
        XCTAssertTrue(minimum.appears(within: 5))
        XCTAssertEqual(minimum.value as? String, ".50")
        XCTAssertFalse(app.buttons["price-previous"].isEnabled)
        app.buttons["price-next"].tap()
        XCTAssertEqual(minimum.value as? String, "0.50")
        let maximum = app.textFields["Max Retail"]
        maximum.typeText("1.2.3")
        app.buttons["price-keyboard-done"].tap()
        XCTAssertTrue(error(in: app).appears(within: 3))
        XCTAssertEqual(maximum.value as? String, "1.2.3")
        maximum.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "2")
        app.buttons["price-previous"].tap()
        XCTAssertEqual(maximum.value as? String, "2.00")
        app.buttons["price-next"].tap()
        app.buttons["price-next"].tap()
        app.buttons["price-next"].tap()
        XCTAssertFalse(app.buttons["price-next"].isEnabled)
        app.buttons["price-keyboard-done"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.disappears(within: 3))
    }

    func testSheetDoneValidatesResetClearsAndReopeningLoadsCommittedValues() {
        continueAfterFailure = false
        let app = launch("pricing-results")
        let minimum = openFilter(in: app)
        minimum.tap()
        waitForKeyboardLayout(in: app)
        XCTAssertEqual(minimum.value as? String, "")
        minimum.typeText("1.2.3")
        app.buttons["price-filter-done"].tap()
        XCTAssertTrue(error(in: app).appears(within: 3))
        XCTAssertTrue(app.buttons["price-filter-done"].exists)
        waitForKeyboardLayout(in: app)
        minimum.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + ".50")
        app.buttons["price-filter-done"].tap()
        XCTAssertTrue(app.buttons["price-filter-done"].disappears(within: 3))
        let reopened = openFilter(in: app)
        XCTAssertEqual(reopened.value as? String, "0.50")
        tapResetFilters(in: app)
        capture("filter-reset")
        XCTAssertEqual(reopened.value as? String, "Any")
        XCTAssertFalse(error(in: app).exists)
        app.buttons["price-filter-done"].tap()
        XCTAssertTrue(app.buttons["price-filter-done"].disappears(within: 3))
    }

    func testCloseAndSwipePutFiltersBackAndDoneKeepsThem() {
        continueAfterFailure = false
        let app = launch("pricing-results")
        openFilterSheet(in: app)
        let foil = app.switches["Foil only"]
        for _ in 0..<8 where !foil.isOnScreen { app.swipeUp() }
        foil.switches.firstMatch.tap()
        XCTAssertEqual(foil.value as? String, "1")
        capture("filter-set")
        app.buttons["price-filter-done"].tap()
        XCTAssertTrue(app.buttons["price-filter-done"].disappears(within: 5))

        // Reset and an unfinished price, then X.
        openFilterSheet(in: app)
        tapResetFilters(in: app)
        XCTAssertFalse(app.buttons["price-filter-reset"].isEnabled)
        let minimum = app.textFields["Min Retail"]
        minimum.tap()
        minimum.typeText("1.2.3")
        app.navigationBars["Filter"].buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["price-filter-done"].disappears(within: 5))

        // A valid price still being typed, then a swipe.
        XCTAssertEqual(openFilter(in: app).value as? String, "Any")
        minimum.tap()
        minimum.typeText("5")
        let bar = app.navigationBars["Filter"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        bar.press(forDuration: 0.05, thenDragTo: bar.withOffset(CGVector(dx: 0, dy: 600)))
        XCTAssertTrue(app.buttons["price-filter-done"].disappears(within: 5))

        openFilterSheet(in: app)
        for _ in 0..<8 where !foil.isOnScreen { app.swipeUp() }
        XCTAssertEqual(foil.value as? String, "1")
        XCTAssertEqual(revealMinimum(in: app).value as? String, "Any")
    }

    func testFirstSeparatorAndHardwareReturn() {
        continueAfterFailure = false
        let app = launch("pricing-filter")
        let minimum = revealMinimum(in: app)
        minimum.tap()
        minimum.typeText(".")
        XCTAssertEqual(minimum.value as? String, ".")
        minimum.typeText("50\n")
        XCTAssertEqual(minimum.value as? String, "0.50")
        app.textFields["Max Retail"].typeText("2\n")
        app.textFields["Min Buylist"].typeText("1\n")
        app.textFields["Max Buylist"].typeText("3\n")
        XCTAssertTrue(app.keyboards.firstMatch.disappears(within: 3))
        XCTAssertEqual(app.textFields["Max Buylist"].value as? String, "3.00")
    }

    func testEachClearButtonEmptiesOnlyItsFieldAndKeepsEditing() {
        continueAfterFailure = false
        let app = launch("pricing-filter-editing")
        let labels = ["Min Retail", "Max Retail", "Min Buylist", "Max Buylist"]
        for (index, label) in labels.enumerated() {
            let field = app.textFields[label]
            if index > 0 { field.typeText("2") }
            let clear = app.buttons["Clear " + label]
            XCTAssertTrue(clear.appears(within: 3))
            clear.tap()
            XCTAssertEqual(field.value as? String, "")
            XCTAssertTrue(clear.disappears(within: 3))
            field.typeText("3")
            XCTAssertEqual(field.value as? String, "3")
            XCTAssertTrue(clear.exists)
            if index < 3 { app.buttons["price-next"].tap() }
        }
        XCTAssertEqual(app.textFields["Min Retail"].value as? String, "3.00")
        XCTAssertEqual(app.textFields["Max Retail"].value as? String, "3.00")
        XCTAssertEqual(app.textFields["Min Buylist"].value as? String, "3.00")
    }

    func testClearRemovesInvalidDraftErrorAndKeepsKeyboardOpen() {
        continueAfterFailure = false
        let app = launch("pricing-filter-invalid")
        XCTAssertTrue(error(in: app).appears(within: 5))
        app.buttons["Clear Min Retail"].tap()
        XCTAssertTrue(error(in: app).disappears(within: 3))
        XCTAssertEqual(app.textFields["Min Retail"].value as? String, "")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        app.textFields["Min Retail"].typeText(".50")
        XCTAssertEqual(app.textFields["Min Retail"].value as? String, ".50")
    }

    func testClearingAnotherFieldMovesEditingToThatField() {
        continueAfterFailure = false
        let app = launch("pricing-filter-editing")
        XCTAssertTrue(app.buttons["price-next"].appears(within: 5))
        app.buttons["price-next"].tap()
        app.textFields["Max Retail"].typeText("2")
        app.buttons["price-next"].tap()
        app.buttons["Clear Max Retail"].tap()
        app.textFields["Max Retail"].typeText("4")
        XCTAssertEqual(app.textFields["Max Retail"].value as? String, "4")
        XCTAssertEqual(app.textFields["Min Retail"].value as? String, "0.50")
    }

    func testEmptyFocusTypingAndClearKeepLayoutStable() {
        continueAfterFailure = false
        let app = launch("pricing-filter")
        let field = revealMinimum(in: app)
        XCTAssertEqual(field.value as? String, "Any")
        capture("Empty-unfocused")
        field.tap()
        waitForKeyboardLayout(in: app)
        XCTAssertEqual(field.value as? String, "")
        capture("Empty-focused")
        let width = field.frame.width
        let height = field.frame.height
        field.typeText("1")
        XCTAssertEqual(field.frame.width, width, accuracy: 0.5)
        XCTAssertEqual(field.frame.height, height, accuracy: 0.5)
        capture("First-character")
        app.buttons["Clear Min Retail"].tap()
        XCTAssertEqual(field.value as? String, "")
        XCTAssertEqual(field.frame.width, width, accuracy: 0.5)
        XCTAssertEqual(field.frame.height, height, accuracy: 0.5)
        waitForKeyboardLayout(in: app, allowingIPadKeyboardIssue: true)
        capture("Cleared-focused")
        field.typeText(".50")
        let maximum = app.textFields["Max Retail"]
        if maximum.frame.maxY > app.buttons["price-keyboard-done"].frame.minY {
            // Smaller screens have it behind the keyboard until the list is scrolled.
            let start = field.coordinate(withNormalizedOffset: .zero)
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -150)))
        }
        maximum.tap()
        XCTAssertEqual(field.value as? String, "0.50")
        XCTAssertEqual(app.textFields["Max Retail"].value as? String, "")
    }

    func testLargestTextKeepsKeyboardNavigationAndClearAvailable() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UI_PREVIEW_ROUTE", "pricing-filter-editing",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        // The text size belongs to this launch, so the next test must not go on using it. A failure skips `defer`.
        addTeardownBlock { @MainActor in app.terminate() }
        app.launch()
        waitForKeyboardLayout(in: app)
        let field = app.textFields["Min Retail"]
        XCTAssertTrue(field.appears(within: 5))
        XCTAssertGreaterThan(field.frame.height, 40, "The test must exercise accessibility-sized text")
        let next = app.buttons["price-next"]
        XCTAssertTrue(next.appears(within: 3))
        XCTAssertTrue(next.isHittable)
        app.buttons["Clear Min Retail"].tap()
        XCTAssertEqual(field.value as? String, "")
        field.typeText("2")
        next.tap()
        XCTAssertEqual(field.value as? String, "2.00")
        app.buttons["price-previous"].tap()
        app.buttons["price-keyboard-done"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.disappears(within: 3))
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(_ route: String) -> XCUIApplication {
        let app = XCUIApplication()
        showFixture(route, in: app)
        if route == "pricing-filter-editing" || route == "pricing-filter-invalid" {
            waitForKeyboardLayout(in: app)
        }
        return app
    }

    private func waitForKeyboardLayout(in app: XCUIApplication, allowingIPadKeyboardIssue: Bool = false) {
        XCTAssertTrue(app.keyboards.firstMatch.appears(within: 5))
        var previousFrame = CGRect.zero
        // Two equal frames count as settled, so leave time between looks for the keyboard to move.
        let settled = waitUntil(timeout: 5, interval: 0.3) {
            let field = app.textFields["Min Retail"]
            let frame = field.frame
            let toolbar = app.buttons["price-keyboard-done"]
            let stable = frame == previousFrame
            previousFrame = frame
            return stable && field.isHittable && field.placeholderValue != "Any"
                && toolbar.isHittable && frame.maxY <= toolbar.frame.minY
        }
        if !settled { capture("Keyboard-layout-timeout") }
        XCTAssertTrue(settled)
        let expectsIPadIssue = allowingIPadKeyboardIssue && UIDevice.current.userInterfaceIdiom == .pad
        // Give the keyboard time to minimize after Clear, or the check below could come too early to notice.
        if allowingIPadKeyboardIssue { settle() }
        let keysAreReady = waitUntil(timeout: 5) { app.keyboards.firstMatch.keys["1"].isHittable }
        let assertKeyboardVisible = {
            XCTAssertTrue(keysAreReady, "Software keyboard keys must remain tappable")
        }
        if expectsIPadIssue {
            XCTExpectFailure("iPadOS can minimize the keyboard after Clear in a SwiftUI List; deferred") {
                assertKeyboardVisible()
            }
        } else {
            assertKeyboardVisible()
        }
    }

    private func tapResetFilters(in app: XCUIApplication) {
        let reset = app.buttons["price-filter-reset"]
        for _ in 0..<8 where !reset.isOnScreen { app.swipeUp() }
        reset.tap()
    }

    private func openFilter(in app: XCUIApplication) -> XCUIElement {
        openFilterSheet(in: app)
        return revealMinimum(in: app)
    }

    private func openFilterSheet(in app: XCUIApplication) {
        let filter = app.buttons["Filter cards"]
        XCTAssertTrue(filter.appears(within: 5))
        filter.tap()
        XCTAssertTrue(app.buttons["price-filter-done"].appears(within: 5))
    }

    private func revealMinimum(in app: XCUIApplication) -> XCUIElement {
        let minimum = app.textFields["Min Retail"]
        for _ in 0..<8 {
            if minimum.isOnScreen, app.frame.contains(minimum.frame) { return minimum }
            app.swipeUp()
        }
        XCTFail("Min Retail did not become visible")
        return minimum
    }

    private func error(in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Enter a valid price.")).firstMatch
    }
}
