#if DEBUG
import SwiftData
import SwiftUI

/// Verify mode with sample cards. Pictures other than the first card's need a network connection.
public struct VerifyFixtureView: View {
    private let route: String
    private let container: ModelContainer?
    private let items: [CollectionItem]
    private let appModel = AppModel()

    public init(route: String, scanData: Data) {
        self.route = route
        items = Self.makeItems(scanData: scanData)
        container = try? ModelContainer(
            for: CollectionItem.self, CardCollection.self, Deck.self, RecognitionFeedbackEvent.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        for item in items { container?.mainContext.insert(item) }
        if route == "verify-summary" {
            for item in items where item.review == nil { item.review = .accepted }
            items.last?.review = .rejected
        }
        try? container?.mainContext.save()
    }

    public var body: some View {
        if let container {
            content.modelContainer(container).environment(appModel)
        } else {
            Text("Unable to load verify fixture.")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch route {
        case "verify-results": ResultsView()
        case "verify-printings":
            NavigationStack { PrintingPicker(card: items[1]) { _ in } }
        case "verify-summary":
            NavigationStack { VerifyView(session: finishedSession) }
        default:
            NavigationStack { VerifyView(session: VerifySession(list: items)) }
        }
    }

    private var finishedSession: VerifySession {
        let session = VerifySession(list: items)
        session.restart(with: nil)
        return session
    }

    private static func makeItems(scanData: Data) -> [CollectionItem] {
        let protection = CollectionItem(
            title: "Teferi’s Protection", edition: "Commander 2017", setCode: "C17", collectorNumber: "8",
            rarity: "rare", scryfallId: "77f130c7-0138-4a1a-9f67-62d2c302dc48",
            imageUrl: "https://fixtures.invalid/result-artwork.jpg", priceRetail: "$34.99", priceBuy: "$28.00"
        )
        protection.resultScanJPEG = scanData
        let counterspell = CollectionItem(
            title: "Counterspell", edition: "Dominaria Remastered", setCode: "DMR", collectorNumber: "45",
            rarity: "common", scryfallId: "02da8709-4228-4fed-9d2d-781e686661df"
        )
        counterspell.isPrintingUncertain = true
        counterspell.printingConfidence = 0.6
        let ring = CollectionItem(
            title: "Sol Ring", edition: "Commander Masters", setCode: "CMM", collectorNumber: "410", foil: true,
            rarity: "uncommon", scryfallId: "46ca0b66-a000-4483-b916-f5b89e710244", quantity: 2
        )
        let bolt = CollectionItem(
            title: "Lightning Bolt", edition: "Double Masters 2022", setCode: "2X2", collectorNumber: "117",
            rarity: "common", scryfallId: "f29ba16f-c8fb-42fe-aabf-87089cb214a7"
        )
        ring.review = .accepted
        bolt.review = .rejected
        let items = [protection, counterspell, ring, bolt]
        for (index, item) in items.enumerated() { item.addedAt = Date(timeIntervalSinceNow: -Double(index)) }
        return items
    }
}
#endif
