import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import MTGScannerKit

/// Uses the real tab bar, which decides the selected tab that Undo depends on.
@MainActor
final class UndoDeleteTabTests: XCTestCase {
    // SwiftUI keeps the closed screen's queries for a while. Without their database, the next test that saves crashes.
    private static var containers = [ModelContainer]()

    func testUndoAppearsInResultsAndRestoresTheCard() async throws {
        let container = try ModelContainer(
            for: CollectionItem.self, CardCollection.self, Deck.self, RecognitionFeedbackEvent.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        Self.containers.append(container)
        let context = container.mainContext
        let app = AppModel()
        app.modelContext = context
        let library = LibraryViewModel()
        library.modelContext = context
        let item = CollectionItem(title: "Lightning Bolt", edition: "Magic 2011")
        context.insert(item)
        try context.save()
        app.deleteUndo.register([item], in: .results)
        context.delete(item)
        try context.save()
        app.selectTab(.results)

        let view = RootTabView { _, _ in AnyView(Color.clear) }
            .environment(app).environment(library).environment(\.scenePhase, .active).modelContainer(container)
        let window = makeScanCountWindow(view: view)
        defer { closeScanCountWindow(window) }
        try await waitForFeedback { undoButton(in: window) != nil }
        try activateFeedbackButton(XCTUnwrap(undoButton(in: window)))
        XCTAssertEqual(try context.fetch(FetchDescriptor<CollectionItem>()).map(\.title), ["Lightning Bolt"])
        try await waitForFeedback { undoButton(in: window) == nil }
    }

    func testCollectionsAndDecksUndoInLibrary() {
        XCTAssertEqual(CardDeleteUndoScope.collection(UUID()).tab, .library)
        XCTAssertEqual(CardDeleteUndoScope.deck(UUID()).tab, .library)
    }

    private func undoButton(in window: UIWindow) -> UIBarButtonItem? {
        func bars(in view: UIView) -> [UINavigationBar] {
            (view as? UINavigationBar).map { [$0] } ?? view.subviews.flatMap(bars)
        }
        window.layoutIfNeeded()
        return bars(in: window).compactMap(\.topItem).flatMap(\.trailingItemGroups).flatMap(\.barButtonItems)
            .first { $0.title == "Undo Delete" }
    }
}
