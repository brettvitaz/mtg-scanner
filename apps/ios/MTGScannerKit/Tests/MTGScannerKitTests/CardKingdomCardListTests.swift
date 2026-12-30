import SwiftUI
import ViewInspector
import XCTest
@testable import MTGScannerKit

@MainActor
final class CardKingdomCardListTests: XCTestCase {
    func testCardNameLinesCombinePrintingsAndSortByName() {
        let list = CardKingdomCardList(items: [
            CollectionItem(title: "Welding Jar", edition: "Mirrodin", setCode: "MRD", quantity: 4),
            CollectionItem(title: "Ancient Den", edition: "Mirrodin", setCode: "MRD", foil: true, quantity: 3),
            CollectionItem(title: "Ancient Den ", edition: "Commander", setCode: "C21")
        ])
        XCTAssertEqual(list.lines(format: .cardName), ["4 Ancient Den", "4 Welding Jar"])
        XCTAssertEqual(list.text(format: .cardName), "4 Ancient Den\n4 Welding Jar")
    }

    func testExactLinesKeepPrintingsAndFinishesApart() {
        let list = CardKingdomCardList(items: [
            CollectionItem(title: "Plains", edition: "M20", setCode: "m20", collectorNumber: "261", quantity: 4),
            CollectionItem(title: "Plains", edition: "M20", setCode: "M20", collectorNumber: "261", foil: true),
            CollectionItem(title: "Plains", edition: "M20", setCode: "M20", collectorNumber: "261", quantity: 2)
        ])
        XCTAssertEqual(list.lines(format: .exactPrinting), ["6 Plains [M20] 261", "1 Plains [M20] 261 *F*"])
    }

    func testExactLineOmitsMissingNumberAndUsesOnlyTheNameWithoutASet() {
        let noNumber = CollectionItem(title: "Plains", edition: "", setCode: "M20", foil: true)
        let noSet = CollectionItem(title: "Plains", edition: "", collectorNumber: "261", foil: true, quantity: 2)
        let blankSet = CollectionItem(title: "Plains", edition: "", setCode: " ")
        let list = CardKingdomCardList(items: [noNumber, noSet, blankSet])
        XCTAssertEqual(list.lines(format: .exactPrinting), ["3 Plains", "1 Plains [M20] *F*"])
        XCTAssertEqual(list.unknownPrintingQuantity, 3)
    }

    func testListKeepsItsValuesWhenASavedCardChanges() {
        let item = CollectionItem(title: "Plains", edition: "", quantity: 2)
        let list = CardKingdomCardList(items: [item])
        item.title = "Island"
        item.quantity = 9
        XCTAssertEqual(list.lines(format: .cardName), ["2 Plains"])
        XCTAssertEqual(list.totalQuantity, 2)
    }

    func testAnUncertainPrintingIsSentByNameOnly() {
        let unsure = CollectionItem(title: "Plains", edition: "M20", setCode: "M20", collectorNumber: "261", foil: true)
        unsure.isPrintingUncertain = true
        let list = CardKingdomCardList(items: [unsure])
        XCTAssertEqual(list.lines(format: .exactPrinting), ["1 Plains"])
        XCTAssertEqual(list.unknownPrintingQuantity, 1)
    }

    func testBuyingCountsSeparateZeroAndUnknown() {
        let list = CardKingdomCardList(items: [
            CollectionItem(title: "Buying", edition: "", qtyBuying: 3, quantity: 5),
            CollectionItem(title: "Not buying", edition: "", qtyBuying: 0, quantity: 2),
            CollectionItem(title: "Unknown", edition: "", quantity: 3)
        ])
        XCTAssertEqual(list.notBuyingQuantity, 2)
        XCTAssertEqual(list.unknownBuyingQuantity, 3)
    }

    func testBuylistTotalLeavesOutCardsCardKingdomIsNotBuying() {
        let buying = CollectionItem(title: "Buying", edition: "", priceRetail: "$2.00", priceBuy: "$1.00",
                                    qtyBuying: 3, quantity: 2)
        let notBuying = CollectionItem(title: "Not buying", edition: "", priceRetail: "$0.50", priceBuy: "$0.11",
                                       qtyBuying: 0)
        let unknown = CollectionItem(title: "Unknown", edition: "", priceRetail: "$0.75", priceBuy: "$0.25")
        let list = CardKingdomCardList(items: [buying, notBuying, unknown])
        XCTAssertEqual(list.buylist.displayAmount, "$2.25")
        XCTAssertEqual(list.retail.displayAmount, "$5.25")

        let noneBought = CardKingdomCardList(items: [notBuying])
        XCTAssertEqual(noneBought.buylist.displayAmount, "$0.00")
        XCTAssertEqual(noneBought.retail.displayAmount, "$0.50")
    }

    func testRequestIsFormPostThatDecodesBackToTheList() throws {
        let request = try XCTUnwrap(CardKingdomBuilderRequest.post(lines: ["1 R&D + Co = 5%", "2 Lim-Dûl's Vault"]))
        XCTAssertEqual(request.url?.absoluteString, "https://www.cardkingdom.com/builder")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
        let body = String(bytes: try XCTUnwrap(request.httpBody), encoding: .utf8)
        XCTAssertEqual(body, "c=1%20R%26D%20%2B%20Co%20%3D%205%25%0D%0A2%20Lim-D%C3%BBl%27s%20Vault")
    }

    func testLinkMatchesTheFormTheBuilderAccepts() throws {
        let list = CardKingdomCardList(items: [
            CollectionItem(title: "Plains", edition: "", setCode: "M20", collectorNumber: "261",
                           foil: true, quantity: 4),
            CollectionItem(title: "Lightning Bolt", edition: "", quantity: 4)
        ])
        let link = try XCTUnwrap(CardKingdomBuilderRequest.link(lines: list.lines(format: .exactPrinting)))
        XCTAssertEqual(link.absoluteString, "https://www.cardkingdom.com/builder"
            + "?c=4%20Lightning%20Bolt%7C%7C4%20Plains%20%5BM20%5D%20261%20*F*")
    }

    func testLinkStopsAtTheLengthLimit() {
        let room = CardKingdomBuilderRequest.maximumLinkLength - "https://www.cardkingdom.com/builder?c=".count
        XCTAssertNotNil(CardKingdomBuilderRequest.link(lines: [String(repeating: "a", count: room)]))
        XCTAssertNil(CardKingdomBuilderRequest.link(lines: [String(repeating: "a", count: room + 1)]))
    }

    func testOpenButtonSendsShortListToBrowserAndKeepsLongListInApp() throws {
        var opened: [URL] = []
        let browser = OpenURLAction { url in
            opened.append(url)
            return .handled
        }
        let den = CollectionItem(title: "Ancient Den", edition: "", setCode: "MRD", collectorNumber: "278")
        let short = CardKingdomSendView(list: CardKingdomCardList(items: [den])).environment(\.openURL, browser)
        try short.inspect().find(button: "Open Card Kingdom").tap()
        // Exact printing is the default format.
        XCTAssertEqual(opened.map(\.absoluteString),
                       ["https://www.cardkingdom.com/builder?c=1%20Ancient%20Den%20%5BMRD%5D%20278"])

        let many = (1...500).map { CollectionItem(title: "Long card name \($0)", edition: "") }
        let long = CardKingdomSendView(list: CardKingdomCardList(items: many)).environment(\.openURL, browser)
        XCTAssertNoThrow(try long.inspect().find(textWhere: { text, _ in text.contains("opens inside the app") }))
        try long.inspect().find(button: "Open Card Kingdom").tap()
        XCTAssertEqual(opened.count, 1)
    }

    func testSendRequestContainsOnlySelectedCards() throws {
        let chosen = CollectionItem(title: "Chosen", edition: "")
        let state = CardListSelectionState()
        state.selectedItems = [chosen.id]
        state.sendSelected(from: [CollectionItem(title: "Other", edition: ""), chosen])
        XCTAssertEqual(try XCTUnwrap(state.sendRequest).list.lines(format: .cardName), ["1 Chosen"])
    }

    func testPageStateIgnoresReplacedNavigationButReportsFailure() {
        let state = CardKingdomPageState()
        state.failed(URLError(.cancelled))
        XCTAssertNil(state.errorMessage)
        state.failed(URLError(.notConnectedToInternet))
        XCTAssertNotNil(state.errorMessage)
        XCTAssertFalse(state.isLoading)
        state.started()
        XCTAssertNil(state.errorMessage)
        XCTAssertTrue(state.isLoading)
    }
}
