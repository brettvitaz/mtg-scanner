import SwiftData
import XCTest
@testable import MTGScannerKit

@MainActor
final class VerifyDetailsTests: XCTestCase {
    /// A card's details, opened from Verify, can move it to a collection or deck.
    func testACardMovedOutOfResultsIsSkipped() throws {
        let container = try ModelContainer(
            for: CollectionItem.self, CardCollection.self, Deck.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let cards = ["A", "B", "C", "D"].map { CollectionItem(title: $0, edition: "Set") }
        let binder = CardCollection(name: "Binder")
        let deck = Deck(name: "Deck")
        cards.forEach(context.insert)
        context.insert(binder)
        context.insert(deck)
        let session = VerifySession(list: cards)
        session.decide(.accepted, in: context)

        cards[1].collection = binder
        cards[2].deck = deck
        XCTAssertNil(session.current, "Only cards in Results are verified")
        session.skipMissingCards()
        XCTAssertEqual(session.current?.title, "D")
        XCTAssertEqual(session.count(nil), 1)
    }
}
