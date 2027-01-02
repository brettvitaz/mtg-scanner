import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import MTGScannerKit

class ResultIntegrationTestCase: XCTestCase {
    private var savedDefaults: [String: Any] = [:]
    private let keys = ["card_corrections"]

    override func setUp() {
        super.setUp()
        for key in keys { savedDefaults[key] = UserDefaults.standard.object(forKey: key) }
    }

    override func tearDown() {
        for key in keys { UserDefaults.standard.set(savedDefaults[key], forKey: key) }
        super.tearDown()
    }
}

@MainActor
func resultFixture() throws -> (ModelContext, CollectionItem) {
    let container = try ModelContainer(for: CollectionItem.self, CardCollection.self, Deck.self,
                                      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = ModelContext(container)
    let image = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 140)).image { ctx in
        UIColor.blue.setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 140))
    }
    let card = RecognizedCard(title: "Island", edition: "Test", foil: false, confidence: 0.4)
    let item = CollectionItem(from: card)
    item.resultScanJPEG = image.jpegData(compressionQuality: 1)
    context.insert(item)
    try context.save()
    return (context, item)
}

@MainActor
func waitForResult(_ condition: () -> Bool) async throws {
    for _ in 0..<300 {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    XCTFail("The expected state did not settle")
    throw URLError(.timedOut)
}

/// Buttons at the top right, with the one that `.topBarPinnedTrailing` keeps apart from the others.
@MainActor
func trailingBarButtons(of item: UINavigationItem) -> [UIBarButtonItem] {
    (item.trailingItemGroups + [item.pinnedTrailingGroup].compactMap(\.self)).flatMap(\.barButtonItems)
}

@MainActor
func resultToolbarButton(in window: UIWindow, title: String) -> UIBarButtonItem? {
    func find(in view: UIView) -> UIBarButtonItem? {
        if let bar = view as? UINavigationBar, let item = bar.topItem {
            let isEditor = item.title == "Edit Card"
            if isEditor == (title != "Edit") {
                let buttons = title == "Cancel"
                    ? item.leadingItemGroups.flatMap(\.barButtonItems) : trailingBarButtons(of: item)
                if let button = buttons.first { return button }
            }
        }
        return view.subviews.compactMap { find(in: $0) }.first
    }
    func find(in controller: UIViewController) -> UIBarButtonItem? {
        if let presented = controller.presentedViewController, let button = find(in: presented) { return button }
        controller.loadViewIfNeeded()
        controller.view.layoutIfNeeded()
        if let button = find(in: controller.view) { return button }
        return controller.children.compactMap { find(in: $0) }.first
    }
    return window.rootViewController.flatMap { find(in: $0) }
}

@MainActor
func activateToolbarButton(_ button: UIBarButtonItem) throws {
    let action = try XCTUnwrap(button.action)
    let target = try XCTUnwrap(button.target as? NSObject)
    XCTAssertTrue(target.responds(to: action))
    target.perform(action, with: button)
}

@MainActor
func resultViews(in root: UIView) -> [UIView] {
    [root] + root.subviews.flatMap(resultViews)
}
