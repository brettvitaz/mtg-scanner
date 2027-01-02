import SwiftData
import XCTest
@testable import MTGScannerKit

@MainActor
final class CardPricingMigrationTests: XCTestCase {
    func testExistingStoreMigratesAndPreservesCollectionsDecksAndPrices() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "library.store")
        try writeLegacyStore(at: url)
        let schema = Schema([CollectionItem.self, CardCollection.self, Deck.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let items = try container.mainContext.fetch(FetchDescriptor<CollectionItem>())
        XCTAssertEqual(items.count, 3)
        let result = try XCTUnwrap(items.first { $0.collection == nil && $0.deck == nil })
        XCTAssertNil(result.resultScanJPEG)
        let draft = CardEditDraft(card: result.toRecognizedCard())
        draft.isFoil = true
        XCTAssertTrue(draft.save(item: result, context: container.mainContext, merge: false))
        XCTAssertTrue(result.foil)
        let binder = try XCTUnwrap(items.first { $0.collection != nil })
        XCTAssertEqual(binder.collection?.name, "Binder")
        XCTAssertEqual(binder.quantity, 4)
        XCTAssertEqual(binder.priceBuy, "$0.50")
        XCTAssertNil(binder.qtyBuying)
        XCTAssertEqual(items.first { $0.deck != nil }?.deck?.name, "Deck")
        binder.qtyBuying = 3
        try container.mainContext.save()
        XCTAssertEqual(try container.mainContext.fetch(FetchDescriptor<CardCollection>()).first?.items.count, 1)
    }

    /// Earlier versions of the app kept corrections to send to a server.
    /// Opening their store drops those and must lose nothing else.
    func testAStoreWithServerCorrectionsKeepsItsCards() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "library.store")
        // Large enough that the store keeps it in a file of its own.
        let scan = Data(repeating: 7, count: 400_000)
        try writeServerStore(at: url, scan: scan)
        let schema = Schema([CollectionItem.self, CardCollection.self, Deck.self])
        for _ in 0..<2 {
            let container = try ModelContainer(
                for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let items = try container.mainContext.fetch(FetchDescriptor<CollectionItem>())
            XCTAssertEqual(items.count, 3)
            let result = try XCTUnwrap(items.first { $0.collection == nil && $0.deck == nil })
            XCTAssertEqual(result.title, "Scanned")
            XCTAssertEqual(result.resultScanJPEG, scan)
            XCTAssertTrue(result.isPrintingUncertain)
            XCTAssertTrue(result.isNameUncertain)
            XCTAssertTrue(result.isFoilAssumed)
            XCTAssertEqual(result.printingConfidence, 0.6)
            XCTAssertEqual(result.reviewStatus, "rejected")
            let binder = try XCTUnwrap(items.first { $0.collection != nil })
            XCTAssertEqual(binder.collection?.name, "Binder")
            XCTAssertEqual(binder.quantity, 4)
            XCTAssertEqual(binder.qtyBuying, 3)
            XCTAssertEqual(items.first { $0.deck != nil }?.deck?.name, "Deck")
        }
    }

    private func writeServerStore(at url: URL, scan: Data) throws {
        let schema = Schema([ServerCardLibrary.CollectionItem.self, ServerCardLibrary.CardCollection.self,
                             ServerCardLibrary.Deck.self, ServerCardLibrary.RecognitionFeedbackEvent.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = container.mainContext
        let result = ServerCardLibrary.CollectionItem(title: "Scanned", quantity: 1)
        result.resultScanJPEG = scan
        result.originalRecognition = Data("{}".utf8)
        result.isPrintingUncertain = true
        result.isNameUncertain = true
        result.isFoilAssumed = true
        result.printingConfidence = 0.6
        result.reviewStatus = "rejected"
        let binder = ServerCardLibrary.CardCollection(name: "Binder")
        let deck = ServerCardLibrary.Deck(name: "Deck")
        let card = ServerCardLibrary.CollectionItem(title: "Lightning Bolt", quantity: 4)
        card.qtyBuying = 3
        card.collection = binder
        let deckCard = ServerCardLibrary.CollectionItem(title: "Forest", quantity: 2)
        deckCard.deck = deck
        context.insert(binder)
        context.insert(deck)
        for item in [result, card, deckCard] { context.insert(item) }
        context.insert(ServerCardLibrary.RecognitionFeedbackEvent(scanJPEG: scan))
        try context.save()
        XCTAssertEqual(
            try context.fetchCount(FetchDescriptor<ServerCardLibrary.RecognitionFeedbackEvent>()), 1)
    }

    private func writeLegacyStore(at url: URL) throws {
        let schema = Schema([LegacyCardLibrary.CollectionItem.self,
                             LegacyCardLibrary.CardCollection.self, LegacyCardLibrary.Deck.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let binder = LegacyCardLibrary.CardCollection(name: "Binder")
        let deck = LegacyCardLibrary.Deck(name: "Deck")
        let card = LegacyCardLibrary.CollectionItem(title: "Lightning Bolt", quantity: 4)
        card.priceBuy = "$0.50"
        card.priceRetail = "$2.00"
        card.collection = binder
        let deckCard = LegacyCardLibrary.CollectionItem(title: "Forest", quantity: 2)
        deckCard.deck = deck
        container.mainContext.insert(binder)
        container.mainContext.insert(deck)
        container.mainContext.insert(card)
        container.mainContext.insert(deckCard)
        container.mainContext.insert(LegacyCardLibrary.CollectionItem(title: "Legacy result", quantity: 1))
        try container.mainContext.save()
    }
}
