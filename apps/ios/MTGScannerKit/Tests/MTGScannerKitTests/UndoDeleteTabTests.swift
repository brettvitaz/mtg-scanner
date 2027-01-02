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
        context.insert(CollectionItem(title: "Island", edition: "Foundations"))
        try context.save()
        app.selectTab(.results)

        let view = RootTabView { _, _ in AnyView(Color.clear) }
            .environment(app).environment(library).environment(\.scenePhase, .active).modelContainer(container)
        let window = makeScanCountWindow(view: view)
        defer { closeScanCountWindow(window) }
        try await waitForFeedback { bottomInset(in: window) > 0 }
        let inset = bottomInset(in: window)

        app.deleteUndo.register([item], in: .results)
        context.delete(item)
        try context.save()
        // The button takes at least the height of a finger from the list.
        try await waitForFeedback { bottomInset(in: window) >= inset + 44 }

        let deletion = try XCTUnwrap(app.deleteUndo.deletion(in: .results))
        try app.deleteUndo.restore(in: .results, deletionID: deletion.id, context: context, commit: context.save)
        try await waitForFeedback { bottomInset(in: window) == inset }
        XCTAssertEqual(try context.fetch(FetchDescriptor<CollectionItem>()).count, 2)
    }

    func testCollectionsAndDecksUndoInLibrary() {
        XCTAssertEqual(CardDeleteUndoScope.collection(UUID()).tab, .library)
        XCTAssertEqual(CardDeleteUndoScope.deck(UUID()).tab, .library)
    }

    private func bottomInset(in window: UIWindow) -> CGFloat {
        func lists(in view: UIView) -> [UICollectionView] {
            (view as? UICollectionView).map { [$0] } ?? view.subviews.flatMap(lists)
        }
        window.layoutIfNeeded()
        return lists(in: window).first?.adjustedContentInset.bottom ?? 0
    }
}
