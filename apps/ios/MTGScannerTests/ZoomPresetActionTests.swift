import SwiftUI
import XCTest
@testable import MTGScannerKit

/// Runs in the app because SwiftUI builds its accessibility elements only for a visible window.
@MainActor
final class ZoomPresetActionTests: XCTestCase {
    // SwiftUI creates accessibility elements only while an accessibility client is active.
    override func setUpWithError() throws {
        let library = try XCTUnwrap(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW))
        let symbol = try XCTUnwrap(dlsym(library, "_AXSSetAutomationEnabled"))
        unsafeBitCast(symbol, to: (@convention(c) (Int32) -> Void).self)(1)
    }

    func testEveryAnchorPerformsItsNamedAndAdjustableActions() throws {
        var requested: CGFloat = 0
        let window = try show(ZoomPresetControl(currentZoom: 1.9) { requested = $0 })
        defer { window.isHidden = true }
        for family in 1...3 {
            let anchor = try waitForElement("capture-zoom-\(family)", in: window)
            try perform("Select \(family)×", on: anchor)
            XCTAssertEqual(requested, CGFloat(family))
            try perform("Select \(family).5×", on: anchor)
            XCTAssertEqual(requested, CGFloat(family) + 0.5)
            anchor.accessibilityIncrement()
            XCTAssertEqual(requested, 2, accuracy: 0.001)
        }
    }

    private func show(_ view: some View) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        return window
    }

    private func waitForElement(_ identifier: String, in window: UIWindow) throws -> NSObject {
        let deadline = Date.now.addingTimeInterval(5)
        while Date.now < deadline {
            if let element = element(identifier, in: window) { return element }
            RunLoop.main.run(until: .now.addingTimeInterval(0.05))
        }
        return try XCTUnwrap(element(identifier, in: window), "No accessibility element named \(identifier)")
    }

    private func element(_ identifier: String, in parent: NSObject) -> NSObject? {
        // SwiftUI's elements answer this selector without declaring UIAccessibilityIdentification.
        let selector = #selector(getter: UIAccessibilityIdentification.accessibilityIdentifier)
        if parent.responds(to: selector),
           parent.perform(selector)?.takeUnretainedValue() as? String == identifier { return parent }
        let count = parent.accessibilityElementCount()
        let elements = count == NSNotFound ? [] : (0..<count).compactMap {
            parent.accessibilityElement(at: $0) as? NSObject
        }
        let children = elements + ((parent as? UIView)?.subviews ?? [])
        return children.lazy.compactMap { self.element(identifier, in: $0) }.first
    }

    private func perform(_ name: String, on element: NSObject) throws {
        let action = try XCTUnwrap(
            element.accessibilityCustomActions?.first { $0.name == name }, "No action \(name)")
        if let handler = action.actionHandler {
            XCTAssertTrue(handler(action))
        } else {
            _ = (action.target as? NSObject)?.perform(action.selector, with: action)
        }
    }
}
