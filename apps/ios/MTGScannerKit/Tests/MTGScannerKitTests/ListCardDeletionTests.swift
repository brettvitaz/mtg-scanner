import Observation
import SwiftData
import XCTest
@testable import MTGScannerKit

/// Deleting cards from a collection or a deck, as the list pages do.
@MainActor
final class ListCardDeletionTests: XCTestCase {
    func testDeletingCardsTellsTheViewsThatShowTheList() throws {
        for count in [1, 2] {
            for list in makeLists() {
                let context = try makeContext(with: list)
                let changed = expectation(description: "\(list.name) changed, \(count) deleted")
                withObservationTracking { _ = list.items.count } onChange: { changed.fulfill() }
                list.deleteItems(Array(list.items.prefix(count)), in: context)
                wait(for: [changed], timeout: 0)
                XCTAssertEqual(list.items.count, 3 - count)
            }
        }
    }

    func testDeletedCardsAreGoneForGoodAndNeverTurnUpInResults() throws {
        for list in makeLists() {
            let context = try makeContext(with: list)
            let removed = list.items[0]
            let kept = Set(list.items.dropFirst().map(\.id))
            list.deleteItems([removed], in: context)
            XCTAssertTrue(try cardsInResults(context).isEmpty)
            try context.save()
            let saved = try ModelContext(context.container).fetch(FetchDescriptor<CollectionItem>())
            XCTAssertEqual(Set(saved.map(\.id)), kept)
            XCTAssertFalse(saved.contains { $0.isInResults })
        }
    }

    func testUndoBringsDeletedCardsBackToTheSameListOnce() throws {
        for list in makeLists() {
            let context = try makeContext(with: list)
            let all = list.items.map(\.id).sorted()
            let scope: CardDeleteUndoScope = list.kind == .collection ? .collection(list.id) : .deck(list.id)
            let removed = Array(list.items.prefix(2))
            let store = CardDeleteUndoStore()
            store.register(removed, in: scope)
            list.deleteItems(removed, in: context)
            let deletion = try XCTUnwrap(store.deletion(in: scope))
            try store.restore(in: scope, deletionID: deletion.id, context: context, commit: context.save)
            XCTAssertEqual(list.items.map(\.id).sorted(), all)
            let saved = try ModelContext(context.container).fetch(FetchDescriptor<CollectionItem>())
            XCTAssertEqual(saved.map(\.id).sorted(), all)
            XCTAssertEqual(Set(saved.map { $0.collection?.id ?? $0.deck?.id }), [list.id])
        }
    }

    private func makeLists() -> [CardListReference] {
        [.collection(CardCollection(name: "Binder")), .deck(Deck(name: "Deck"))]
    }

    private func makeContext(with list: CardListReference) throws -> ModelContext {
        let container = try ModelContainer(
            for: CollectionItem.self, CardCollection.self, Deck.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        list.insert(in: context)
        for title in ["Bolt", "Ring", "Forest"] {
            let item = CollectionItem(title: title, edition: "Test")
            context.insert(item)
            list.assign(item)
        }
        try context.save()
        return context
    }

    private func cardsInResults(_ context: ModelContext) throws -> [CollectionItem] {
        try context.fetch(FetchDescriptor<CollectionItem>()).filter { !$0.isDeleted && $0.isInResults }
    }
}
