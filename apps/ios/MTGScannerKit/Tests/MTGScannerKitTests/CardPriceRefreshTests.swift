import Observation
import XCTest
@testable import MTGScannerKit

@MainActor
final class CardPriceRefreshTests: XCTestCase {
    private let bolt = "e3285e6b-3e79-4d7c-bf96-d920f973b122"
    private let directory = FileManager.default.temporaryDirectory.appending(path: "prices-\(UUID())")
    private let suiteName = "prices-\(UUID())"

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    func testRefreshUpdatesAlreadyPricedCardsAndBuyingQuantity() async throws {
        let model = try makeModel()
        await model.updatePrices()
        let item = CollectionItem(title: "Lightning Bolt", edition: "Set", scryfallId: bolt, priceRetail: "9.00",
                                  priceBuy: "8.00", qtyBuying: 0)
        await model.refreshPrices(for: [item])
        XCTAssertEqual(item.priceRetail, "1.50")
        XCTAssertEqual(item.priceBuy, "0.50")
        XCTAssertEqual(item.qtyBuying, 4)
    }

    func testAListGetsItsNewPricesInOneStep() async throws {
        let model = try makeModel()
        await model.updatePrices()
        let items = (0..<20).map { _ in
            CollectionItem(title: "Lightning Bolt", edition: "Set", scryfallId: bolt, priceRetail: "9.00")
        }
        let list = PriceWatcher(items: items)
        await model.refreshPrices(for: items)
        try await waitForScanCount { list.pricesAtFirstRedraw != nil }
        XCTAssertEqual(list.pricesAtFirstRedraw, Array(repeating: "1.50", count: items.count))
    }

    func testEachCardInAListGetsItsOwnPrice() async throws {
        let model = try makeModel()
        await model.updatePrices()
        let cards: [(id: String?, foil: Bool, price: String?)] = [
            (bolt, false, "1.50"), (bolt, true, "3.00"), ("not-listed", false, nil), (nil, false, nil)
        ]
        let items = cards.map {
            CollectionItem(title: "Card", edition: "Set", foil: $0.foil, scryfallId: $0.id, priceRetail: "9.00")
        }
        await model.refreshPrices(for: items)
        XCTAssertEqual(items.map(\.priceRetail), cards.map(\.price))
    }

    func testAFailedLookupKeepsTheSavedPrice() async throws {
        let model = try makeModel()
        await model.updatePrices()
        try SQLiteFile(url: directory.appending(path: "prices.sqlite")).run("DROP TABLE prices")
        let item = CollectionItem(title: "Lightning Bolt", edition: "Set", scryfallId: bolt, priceRetail: "9.00")
        await model.refreshPrices(for: [item])
        XCTAssertEqual(item.priceRetail, "9.00")
    }

    func testWithoutAPriceListSavedPricesStayAndOthersAreUnknown() async throws {
        let model = try makeModel()
        let priced = CollectionItem(title: "Lightning Bolt", edition: "Set", scryfallId: bolt, priceBuy: "0.25",
                                    qtyBuying: 2)
        let unknown = CollectionItem(title: "Lightning Bolt", edition: "Set", scryfallId: bolt)
        await model.refreshPrices(for: [priced, unknown])
        XCTAssertEqual(priced.priceBuy, "0.25")
        XCTAssertEqual(priced.qtyBuying, 2)
        XCTAssertNil(unknown.priceBuy)
        XCTAssertNil(unknown.qtyBuying)
    }

    func testAnOpenCardHasNoPriceUntilTheFirstListArrives() async throws {
        let model = try makeModel()
        let item = CollectionItem(title: "Lightning Bolt", edition: "Set", scryfallId: bolt)
        let detail = CardDetailViewModel(card: item.toRecognizedCard(), cropImage: nil)
        await detail.loadPrice(using: model)
        XCTAssertNil(detail.cardPrice)
        XCTAssertFalse(detail.isLoadingPrice)
        await model.updatePrices()
        await detail.loadPrice(using: model)
        XCTAssertEqual(detail.cardPrice?.priceRetail, "1.50")
    }

    private func makeModel() throws -> AppModel {
        let site = FakePriceSite()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let store = CardKingdomPriceStore(directory: directory) { try await site.fetch($0) }
        let model = AppModel(preferences: defaults, priceStore: store)
        model.selectTab(.results)
        return model
    }
}

/// Notes the prices that a list would show when it first redraws.
@MainActor
private final class PriceWatcher {
    private(set) var pricesAtFirstRedraw: [String?]?
    private let items: [CollectionItem]

    init(items: [CollectionItem]) {
        self.items = items
        withObservationTracking {
            for item in items { _ = item.priceRetail }
        } onChange: {
            Task { @MainActor in self.pricesAtFirstRedraw = self.items.map(\.priceRetail) }
        }
    }
}
