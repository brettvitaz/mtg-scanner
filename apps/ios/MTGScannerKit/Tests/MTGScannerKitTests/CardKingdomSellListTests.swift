import SwiftUI
import ViewInspector
import XCTest
@testable import MTGScannerKit

@MainActor
final class CardKingdomSellListTests: XCTestCase {
    func testCardNameLinesCombinePrintingsAndSortByName() {
        let list = CardKingdomSellList(items: [
            CollectionItem(title: "Welding Jar", edition: "Mirrodin", setCode: "MRD", quantity: 4),
            CollectionItem(title: "Ancient Den", edition: "Mirrodin", setCode: "MRD", foil: true, quantity: 3),
            CollectionItem(title: "Ancient Den ", edition: "Commander", setCode: "C21")
        ])
        XCTAssertEqual(list.lines(format: .cardName), ["4 Ancient Den", "4 Welding Jar"])
        XCTAssertEqual(list.text(format: .cardName), "4 Ancient Den\n4 Welding Jar")
    }

    func testExactLinesKeepPrintingsAndFinishesApart() {
        let list = CardKingdomSellList(items: [
            CollectionItem(title: "Plains", edition: "M20", setCode: "m20", collectorNumber: "261", quantity: 4),
            CollectionItem(title: "Plains", edition: "M20", setCode: "M20", collectorNumber: "261", foil: true),
            CollectionItem(title: "Plains", edition: "M20", setCode: "M20", collectorNumber: "261", quantity: 2)
        ])
        XCTAssertEqual(list.lines(format: .exactPrinting), ["6 Plains [M20] 261", "1 Plains [M20] 261 *F*"])
    }

    func testExactLineOmitsMissingDetails() {
        let format = CardKingdomListFormat.exactPrinting
        XCTAssertEqual(format.description(of: CollectionItem(title: "Plains", edition: "", setCode: "M20")),
                       "Plains [M20]")
        XCTAssertEqual(format.description(of: CollectionItem(title: "Plains", edition: "", collectorNumber: "261")),
                       "Plains")
        XCTAssertEqual(format.description(of: CollectionItem(title: "Plains", edition: "", setCode: " ", foil: true)),
                       "Plains *F*")
    }

    func testBuyingCountsSeparateZeroAndUnknown() {
        let list = CardKingdomSellList(items: [
            CollectionItem(title: "Buying", edition: "", qtyBuying: 3, quantity: 5),
            CollectionItem(title: "Not buying", edition: "", qtyBuying: 0, quantity: 2),
            CollectionItem(title: "Unknown", edition: "", quantity: 3)
        ])
        XCTAssertEqual(list.notBuyingQuantity, 2)
        XCTAssertEqual(list.unknownBuyingQuantity, 3)
    }

    func testRequestIsFormPostThatDecodesBackToTheList() throws {
        let request = try XCTUnwrap(CardKingdomBuilderRequest.post(list: "1 R&D + Co = 5%\n2 Lim-Dûl's Vault"))
        XCTAssertEqual(request.url?.absoluteString, "https://www.cardkingdom.com/builder")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
        let body = String(bytes: try XCTUnwrap(request.httpBody), encoding: .utf8)
        XCTAssertEqual(body, "c=1%20R%26D%20%2B%20Co%20%3D%205%25%0D%0A2%20Lim-D%C3%BBl%27s%20Vault")
    }

    func testLinkCarriesTheListInTheQuery() throws {
        let link = try XCTUnwrap(CardKingdomBuilderRequest.link(list: "4 Ancient Den\n1 R&D + Co"))
        XCTAssertEqual(link.absoluteString,
                       "https://www.cardkingdom.com/builder?c=4%20Ancient%20Den%0D%0A1%20R%26D%20%2B%20Co")
    }

    func testLinkStopsAtTheLengthLimit() {
        let room = CardKingdomBuilderRequest.maximumLinkLength - "https://www.cardkingdom.com/builder?c=".count
        XCTAssertNotNil(CardKingdomBuilderRequest.link(list: String(repeating: "a", count: room)))
        XCTAssertNil(CardKingdomBuilderRequest.link(list: String(repeating: "a", count: room + 1)))
    }

    func testOpenButtonSendsShortListToBrowserAndKeepsLongListInApp() throws {
        var opened: [URL] = []
        let browser = OpenURLAction { url in
            opened.append(url)
            return .handled
        }
        let den = CollectionItem(title: "Ancient Den", edition: "", quantity: 4)
        let short = CardKingdomSellSheet(list: CardKingdomSellList(items: [den])).environment(\.openURL, browser)
        try short.inspect().find(button: "Open Card Kingdom").tap()
        XCTAssertEqual(opened.map(\.absoluteString), ["https://www.cardkingdom.com/builder?c=4%20Ancient%20Den"])

        let many = (1...500).map { CollectionItem(title: "Long card name \($0)", edition: "") }
        let long = CardKingdomSellSheet(list: CardKingdomSellList(items: many)).environment(\.openURL, browser)
        XCTAssertNoThrow(try long.inspect().find(textWhere: { text, _ in text.contains("opens inside the app") }))
        try long.inspect().find(button: "Open Card Kingdom").tap()
        XCTAssertEqual(opened.count, 1)
    }

    func testSellRequestContainsOnlySelectedCards() throws {
        let chosen = CollectionItem(title: "Chosen", edition: "")
        let state = CardListSelectionState()
        state.selectedItems = [chosen.id]
        state.sellSelected(from: [CollectionItem(title: "Other", edition: ""), chosen])
        XCTAssertEqual(try XCTUnwrap(state.sellRequest).items.map(\.title), ["Chosen"])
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
