import XCTest

extension XCUIElement {
    /// `isHittable` alone looks for a missing element three times, a second apart, before it says no.
    var isOnScreen: Bool { exists && isHittable }

    /// Like `waitForExistence`, which looks for the first time only after a second.
    func appears(within timeout: TimeInterval) -> Bool {
        MTGScannerUITests.waitUntil(timeout: timeout) { self.exists }
    }

    func disappears(within timeout: TimeInterval) -> Bool {
        MTGScannerUITests.waitUntil(timeout: timeout) { !self.exists }
    }

    /// Waits until this element exists and matches. `XCTNSPredicateExpectation` looks only once a second and
    /// spends the first second waiting even when the element already matches, which adds up over a run.
    func waitUntil(_ format: String, _ arguments: Any..., timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate(format: format, argumentArray: arguments)
        return MTGScannerUITests.waitUntil(timeout: timeout) { self.exists && predicate.evaluate(with: self) }
    }
}

/// Checks right away, then again every `interval` seconds until `condition` holds or time runs out.
@MainActor
func waitUntil(timeout: TimeInterval, interval: TimeInterval = 0.05, _ condition: () -> Bool) -> Bool {
    let deadline = Date(timeIntervalSinceNow: timeout)
    while !condition() {
        guard Date() < deadline else { return false }
        settle(for: interval)
    }
    return true
}

/// Gives a wrong late change time to appear before a check that something stayed the same.
@MainActor
func settle(for duration: TimeInterval = 1) {
    RunLoop.current.run(until: Date(timeIntervalSinceNow: duration))
}
