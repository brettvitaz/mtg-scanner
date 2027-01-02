import XCTest

/// The app launch that the tests of one runner share.
@MainActor
private enum SharedFixtureApp {
    static let requests = FileManager.default.temporaryDirectory.appending(path: "route-\(UUID().uuidString).json")
    static var isReady = false
}

extension XCUIApplication {
    /// Opens or closes the search of a card list. Before iOS 27 the button is in the menu of the list.
    @MainActor
    func toggleListSearch() {
        let button = buttons.matching(NSPredicate(format: "label IN {'Search', 'Close search'}")).firstMatch
        if !button.exists { buttons["More options"].firstMatch.tap() }
        button.tap()
    }

    /// Opens the filters of a card list.
    @MainActor
    func openListFilter() {
        buttons["Sort and Filter"].firstMatch.tap()
        buttons["Filter…"].firstMatch.tap()
    }
}

extension XCTestCase {
    /// Shows a preview route built from scratch. The app is launched only when it is not already running for
    /// fixtures; launching and quitting it for every route took longer than the checks themselves.
    ///
    /// A test that launches the app its own way must terminate it when done.
    @MainActor
    func showFixture(_ route: String, in app: XCUIApplication, defaults: [String: String] = [:]) {
#if targetEnvironment(simulator)
        let requests = SharedFixtureApp.requests
        let shown = requests.appendingPathExtension("shown")
        let id = UUID().uuidString
        let request: [String: Any] = ["id": id, "route": route, "defaults": defaults]
        do {
            try JSONSerialization.data(withJSONObject: request).write(to: requests, options: .atomic)
        } catch {
            return XCTFail("Could not ask for \(route): \(error)")
        }
        if !SharedFixtureApp.isReady || app.state != .runningForeground {
            app.launchArguments = ["-UI_TEST_ROUTE_REQUEST", requests.path]
            app.launch()
            SharedFixtureApp.isReady = true
        }
        addTeardownBlock { @MainActor in
            // Whatever went wrong must not reach the next test.
            if (self.testRun?.totalFailureCount ?? 0) > 0 { app.terminate() }
        }
        XCTAssertTrue(waitUntil(timeout: 10, interval: 0.02) {
            (try? String(contentsOf: shown, encoding: .utf8)) == id
        }, "The app did not show \(route)")
#else
        // A phone keeps the two apps' files apart, so the route goes in with a launch.
        app.launchArguments = ["-UI_PREVIEW_ROUTE", route] + defaults.flatMap { ["-\($0.key)", $0.value] }
        app.launch()
#endif
    }
}
