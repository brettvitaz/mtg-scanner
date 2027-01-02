import XCTest

@testable import MTGScannerKit

final class AccessibilitySummaryTests: XCTestCase {

    @MainActor
    func testCollectionItemRowSummaryIncludesCoreCardDetails() {
        let item = CollectionItem(
            title: "Lightning Bolt",
            edition: "Magic 2010",
            collectorNumber: "146",
            foil: true,
            priceRetail: "1.25",
            priceBuy: "0.50",
            quantity: 3
        )

        XCTAssertEqual(
            CollectionItemRow.accessibilitySummary(for: item),
            "Lightning Bolt, Magic 2010, collector number 146, foil, quantity 3, "
                + "retail price 1.25, buylist price 0.50, CK status unknown"
        )
    }

    @MainActor
    func testCollectionItemRowSummaryNamesTheFoilTreatment() {
        let item = CollectionItem(title: "Szarekh", edition: "40K", foil: true, scryfallId: "a1")
        let treatments = FoilTreatments(lists: ["surgefoil": ["a1"]])
        XCTAssertTrue(CollectionItemRow.accessibilitySummary(for: item, treatments: treatments).contains("surge foil"))
        item.foil = false
        XCTAssertFalse(CollectionItemRow.accessibilitySummary(for: item, treatments: treatments).contains("foil"))
    }
}
