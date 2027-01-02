import SwiftUI
import XCTest
@testable import MTGScannerKit

final class AddCardViewModelTests: XCTestCase {

    // MARK: - Helpers

    private func makePrinting(
        name: String = "Lightning Bolt",
        setCode: String = "M10",
        setName: String? = "Magic 2010",
        collectorNumber: String? = "146",
        finishes: String? = nil
    ) -> CardPrinting {
        CardPrinting(
            name: name,
            setCode: setCode,
            setName: setName,
            collectorNumber: collectorNumber,
            rarity: "common",
            typeLine: "Instant",
            oracleText: "Lightning Bolt deals 3 damage to any target.",
            manaCost: "{R}",
            power: nil,
            toughness: nil,
            loyalty: nil,
            defense: nil,
            scryfallId: "abc-123",
            imageUrl: nil,
            setSymbolUrl: nil,
            cardKingdomUrl: "https://ck.com/bolt",
            cardKingdomFoilUrl: "https://ck.com/bolt-foil",
            colorIdentity: "R",
            finishes: finishes
        )
    }

    // MARK: - Last page

    @MainActor
    func testTheLastPageSaysWhatItDoesAndConfirmsOnceWithACheckMark() async throws {
        let printing = makePrinting()
        var picked: [CardPrinting] = []
        var added: [String] = []
        // Outside its sheet, the page keeps only a view model that it was given.
        let change = AddCardView(initialFinish: .nonFoil, viewModel: AddCardViewModel()) { card, _ in
            picked.append(card)
        }
        try await confirm(change, printing, title: "Change Card", button: "Use Card")
        let addToCollection = AddCardView(viewModel: AddCardViewModel()) { added.append($0.title) }
        try await confirm(addToCollection, printing, title: "Add to Collection", button: "Add")
        let addToDeck = AddCardView(confirmTitle: "Add to Deck", viewModel: AddCardViewModel()) {
            added.append($0.title)
        }
        try await confirm(addToDeck, printing, title: "Add to Deck", button: "Add")
        XCTAssertEqual(picked, [printing])
        XCTAssertEqual(added, [printing.name, printing.name])
    }

    @MainActor
    private func confirm(
        _ sheet: AddCardView, _ printing: CardPrinting, title: String, button name: String
    ) async throws {
        let window = makeScanCountWindow(view: NavigationStack { sheet.confirmView(printing: printing) })
        defer { closeScanCountWindow(window) }
        var button: UIBarButtonItem?
        try await waitForResult {
            button = navigationItem(in: window).map(trailingBarButtons)?.first { $0.title == name }
            return button != nil
        }
        XCTAssertEqual(navigationItem(in: window)?.title, title)
        XCTAssertNotNil(button?.image, "A check mark instead of the words")
        // A quick second tap must not add another card.
        for _ in 0..<2 { try activateToolbarButton(XCTUnwrap(button)) }
    }

    @MainActor
    private func navigationItem(in window: UIWindow) -> UINavigationItem? {
        func find(in view: UIView) -> UINavigationBar? {
            view as? UINavigationBar ?? view.subviews.lazy.compactMap(find).first
        }
        window.layoutIfNeeded()
        return find(in: window)?.topItem
    }

    // MARK: - filteredPrintings

    @MainActor
    func testFilteredPrintingsReturnsAllWhenFilterIsEmpty() {
        let vm = AddCardViewModel()
        vm.printings = [makePrinting(setCode: "M10"), makePrinting(setCode: "2XM")]
        vm.printingFilterText = ""

        XCTAssertEqual(vm.filteredPrintings.count, 2)
    }

    @MainActor
    func testFilteredPrintingsMatchesSetCode() {
        let vm = AddCardViewModel()
        vm.printings = [makePrinting(setCode: "M10"), makePrinting(setCode: "2XM")]
        vm.printingFilterText = "m10"

        let results = vm.filteredPrintings
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].setCode, "M10")
    }

    @MainActor
    func testFilteredPrintingsMatchesSetName() {
        let vm = AddCardViewModel()
        vm.printings = [
            makePrinting(setCode: "M10", setName: "Magic 2010"),
            makePrinting(setCode: "2XM", setName: "Double Masters")
        ]
        vm.printingFilterText = "double"

        let results = vm.filteredPrintings
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].setCode, "2XM")
    }

    @MainActor
    func testFilteredPrintingsMatchesCollectorNumber() {
        let vm = AddCardViewModel()
        vm.printings = [makePrinting(collectorNumber: "146"), makePrinting(collectorNumber: "200")]
        vm.printingFilterText = "146"

        let results = vm.filteredPrintings
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].collectorNumber, "146")
    }

    @MainActor
    func testFilteredPrintingsIsCaseInsensitive() {
        let vm = AddCardViewModel()
        vm.printings = [makePrinting(setCode: "M10", setName: "Magic 2010")]
        vm.printingFilterText = "MAGIC"

        XCTAssertEqual(vm.filteredPrintings.count, 1)
    }

    @MainActor
    func testFilteredPrintingsReturnsEmptyWhenNoMatch() {
        let vm = AddCardViewModel()
        vm.printings = [makePrinting(setCode: "M10", setName: "Magic 2010")]
        vm.printingFilterText = "zzz"

        XCTAssertTrue(vm.filteredPrintings.isEmpty)
    }

    // MARK: - buildCollectionItem

    @MainActor
    func testBuildCollectionItemReflectsViewModelState() {
        let vm = AddCardViewModel()
        vm.quantity = 3
        vm.isFoil = true

        let printing = makePrinting()
        let item = vm.buildCollectionItem(from: printing)

        XCTAssertEqual(item.title, "Lightning Bolt")
        XCTAssertEqual(item.setCode, "M10")
        XCTAssertEqual(item.quantity, 3)
        XCTAssertTrue(item.foil)
    }

    @MainActor
    func testBuildCollectionItemDefaultsToNonFoilQuantityOne() {
        let vm = AddCardViewModel()
        let item = vm.buildCollectionItem(from: makePrinting())

        XCTAssertEqual(item.quantity, 1)
        XCTAssertFalse(item.foil)
    }

    // MARK: - updateSearch redundancy guard

    @MainActor
    func testUpdateSearchSkipsRedundantSearchWhenQueryUnchanged() {
        let vm = AddCardViewModel()
        vm.searchResults = ["Lightning Bolt"]
        vm.lastSearchedQuery = "light"
        vm.searchText = "light"

        vm.updateSearch(using: AppModel())

        XCTAssertFalse(vm.isSearching)
        XCTAssertNil(vm.searchTask)
    }

    // MARK: - CardPrinting finishes helpers

    func testHasFoilWhenFinishesContainsFoil() {
        let printing = makePrinting(finishes: "nonfoil,foil")
        XCTAssertTrue(printing.hasFoil)
    }

    func testHasNonFoilWhenFinishesContainsNonfoil() {
        let printing = makePrinting(finishes: "nonfoil,foil")
        XCTAssertTrue(printing.hasNonFoil)
    }

    func testIsFoilOnlyWhenOnlyFoilFinish() {
        let printing = makePrinting(finishes: "foil")
        XCTAssertTrue(printing.isFoilOnly)
        XCTAssertFalse(printing.isNonFoilOnly)
    }

    func testIsNonFoilOnlyWhenOnlyNonfoilFinish() {
        let printing = makePrinting(finishes: "nonfoil")
        XCTAssertTrue(printing.isNonFoilOnly)
        XCTAssertFalse(printing.isFoilOnly)
    }

    func testFinishesDefaultsToTrueWhenNil() {
        let printing = makePrinting(finishes: nil)
        XCTAssertTrue(printing.hasFoil)
        XCTAssertTrue(printing.hasNonFoil)
        XCTAssertFalse(printing.isFoilOnly)
        XCTAssertFalse(printing.isNonFoilOnly)
    }

    // MARK: - Etched

    @MainActor
    func testAnEtchedCopyIsAddedApartFromFoil() {
        let model = AddCardViewModel()
        model.treatments = FoilTreatments(lists: [FoilTreatments.etchedChoiceKey: ["abc-123"]])
        model.isEtched = true
        XCTAssertFalse(model.hasEtchedChoice(for: makePrinting()), "Non-foil has no choice")
        XCTAssertEqual(model.buildCollectionItem(from: makePrinting()).finish, .nonFoil)
        model.isFoil = true
        XCTAssertTrue(model.hasEtchedChoice(for: makePrinting()))
        XCTAssertEqual(model.buildCollectionItem(from: makePrinting()).finish, .etched)
        model.treatments = FoilTreatments(lists: [:])
        XCTAssertEqual(model.buildCollectionItem(from: makePrinting()).finish, .foil, "Not sold etched")
    }
}
