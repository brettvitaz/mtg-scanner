import SwiftData
import UIKit
import XCTest
@testable import MTGScannerKit

/// The server lowers a card's confidence when it can't match the printing cleanly. Release builds rely on it.
@MainActor
final class ServerConfidenceTests: XCTestCase {
    private let cards = [
        RecognizedCard(title: "Unsure", confidence: 0.74, setCode: "M10"),
        RecognizedCard(title: "Sure", confidence: 0.98, setCode: "M10")
    ]

    func testLowConfidenceFilterFindsCardsTheServerWasUnsureAbout() async throws {
        let container = try makeContainer()
        let cards = cards
        let queue = RecognitionQueue(recognize: { _, _, _, _ in RecognitionResult(cards: cards) })
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in }
        queue.enqueue(image: image, apiBaseURL: "http://localhost", modelContext: container.mainContext)
        for _ in 0..<200 where queue.completedCount == 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(try lowConfidenceTitles(container), ["Unsure"])
    }

    func testPhotosRecognizedOutsideStationKeepTheServersDoubt() throws {
        let container = try makeContainer()
        let app = AppModel()
        app.modelContext = container.mainContext
        app.latestResult = RecognitionResult(cards: cards)
        app.persistRecognizedCards()
        XCTAssertEqual(try lowConfidenceTitles(container), ["Unsure"])
    }

    func testACardCorrectedBeforeSavingIsNotUncertain() throws {
        let container = try makeContainer()
        let name = "server-confidence-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let app = AppModel(preferences: defaults)
        app.modelContext = container.mainContext
        app.latestResult = RecognitionResult(cards: cards)
        app.saveCorrection(CardCorrection(from: cards[0]))
        app.persistRecognizedCards()
        XCTAssertEqual(try lowConfidenceTitles(container), [])
    }

    private func lowConfidenceTitles(_ container: ModelContainer) throws -> [String] {
        let items = try container.mainContext.fetch(FetchDescriptor<CollectionItem>())
        XCTAssertEqual(items.count, 2)
        let filter = CardFilterState()
        filter.lowConfidenceOnly = true
        return filter.apply(to: items).map(\.title)
    }

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: CollectionItem.self, CardCollection.self, Deck.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }
}
