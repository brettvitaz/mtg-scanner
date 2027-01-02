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
