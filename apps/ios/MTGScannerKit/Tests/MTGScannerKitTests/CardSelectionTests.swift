import SwiftData
import SwiftUI
import UIKit
import ViewInspector
import XCTest
@testable import MTGScannerKit

@MainActor
final class CardSelectionTests: XCTestCase {
    // SwiftUI keeps the closed screen's queries for a while. Without their database, the next test that saves crashes.
    private static var containers = [ModelContainer]()

    private let bolt = CollectionItem(title: "Lightning Bolt", edition: "Magic 2011")
    private let island = CollectionItem(title: "Island", edition: "Foundations")
    private let ring = CollectionItem(title: "The One Ring", edition: "The Lord of the Rings")

    // MARK: - Select All

    func testSelectAllPicksOnlyTheCardsShownAndThenDeselects() {
        let selection = selecting([])
        XCTAssertFalse(selection.hasSelectedAll(of: [bolt, island]))
        selection.toggleAll(of: [bolt, island])
        XCTAssertEqual(selection.selectedItems, [bolt.id, island.id])
        XCTAssertTrue(selection.hasSelectedAll(of: [bolt, island]))
        XCTAssertFalse(selection.hasSelectedAll(of: [bolt, island, ring]), "A card that appears later is not selected")
        selection.toggleAll(of: [bolt, island])
        XCTAssertEqual(selection.selectedItems, [])
    }

    func testAnEmptyListIsNotAllSelected() {
        XCTAssertFalse(selecting([bolt]).hasSelectedAll(of: []))
    }

    func testSelectAllKeepsCardsPickedUnderAnotherSearch() {
        let selection = selecting([])
        selection.toggleAll(of: [bolt])
        selection.toggleAll(of: [ring])
        XCTAssertEqual(selection.selectedItems, [bolt.id, ring.id])
        selection.toggleAll(of: [ring])
        XCTAssertEqual(selection.selectedItems, [bolt.id], "Deselect All removes only the cards shown")
    }

    // MARK: - Hidden cards

    func testHiddenCardsAreLeftOutUntilShownAgain() {
        let selection = selecting([bolt, ring])
        let filter = CardFilterState()
        filter.searchText = "bolt"
        let shown = filter.apply(to: [bolt, island, ring])
        XCTAssertEqual(selection.selected(in: shown).map(\.title), ["Lightning Bolt"])
        XCTAssertEqual(selection.navigationTitle("Results", for: shown), "1 Selected")
        selection.transferSelected(from: shown, operation: .move)
        XCTAssertEqual(selection.transferRequest?.items.map(\.title), ["Lightning Bolt"])
        selection.sendSelected(from: shown)
        XCTAssertEqual(selection.sendRequest?.list.lines(format: .cardName), ["1 Lightning Bolt"])
        XCTAssertEqual(selection.navigationTitle("Results", for: [bolt, island, ring]), "2 Selected")
    }

    func testTitleAndStartAndFinish() {
        let selection = CardListSelectionState()
        XCTAssertEqual(selection.navigationTitle("Results", for: [bolt]), "Results")
        selection.start()
        XCTAssertEqual(selection.navigationTitle("Results", for: [bolt]), "Select Cards")
        selection.toggleAll(of: [bolt])
        selection.finish()
        XCTAssertFalse(selection.isSelecting)
        XCTAssertEqual(selection.selectedItems, [])
    }

    // MARK: - Actions

    func testEveryListHandsItsShownCardsToTheActions() async throws {
        let container = try ModelContainer(
            for: CollectionItem.self, CardCollection.self, Deck.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        Self.containers.append(container)
        let context = container.mainContext
        let collection = CardCollection(name: "Binder")
        let deck = Deck(name: "Commander")
        context.insert(collection)
        context.insert(deck)
        for item in [bolt, island, ring] { context.insert(item) }
        bolt.collection = collection
        island.deck = deck
        let inCollection = CollectionDetailView(collection: collection, selection: selecting([bolt])).bottomActionBar
        try checkTransfers(of: inCollection, expecting: "Lightning Bolt")
        let inDeck = DeckDetailView(deck: deck, selection: selecting([island])).bottomActionBar
        try checkTransfers(of: inDeck, expecting: "Island")

        var installed: CardSelectionActionBar?
        let results = ResultsView(selection: [ring.id]) { bar in
            installed = bar
            return AnyView(bar)
        }.environment(AppModel()).modelContainer(container)
        let window = makeScanCountWindow(view: results)
        defer {
            closeScanCountWindow(window)
            installed = nil
        }
        try await waitForFeedback { installed?.shown.isEmpty == false }
        try checkTransfers(of: XCTUnwrap(installed), expecting: "The One Ring")
    }

    func testActionsAreDisabledWithNothingShownSelected() throws {
        var deletions = 0
        for selection in [selecting([]), selecting([ring])] {
            let empty = bar(selection, shown: [bolt, island]) { deletions += 1 }
            for title in ["Copy…", "Move…", "Send…", "Toggle Foil", "Delete"] {
                XCTAssertThrowsError(try empty.inspect().find(button: title).tap(), title)
            }
            XCTAssertTrue(try empty.inspect().find(ViewType.Menu.self).isDisabled())
            XCTAssertNil(selection.transferRequest)
            XCTAssertNil(selection.sendRequest)
        }
        XCTAssertEqual(deletions, 0)
    }

    func testExportContainsOnlySelectedCardsInTheOrderShown() throws {
        var file: ExportActivityItem?
        let binding = Binding(get: { file }, set: { file = $0 })
        let export = bar(selecting([bolt, ring]), shown: [ring, island, bolt], exportFile: binding)
        try export.inspect().find(button: "Export as CSV").tap()
        let csv = try XCTUnwrap(file).file
        XCTAssertEqual(csv.filename, "Binder.csv")
        let lines = try XCTUnwrap(String(data: csv.data, encoding: .utf8)).split(separator: "\n").dropFirst()
        XCTAssertEqual(lines.map { $0.split(separator: ",")[1] }, ["The One Ring", "Lightning Bolt"])
    }

    // MARK: - Helpers

    private func selecting(_ items: [CollectionItem]) -> CardListSelectionState {
        let selection = CardListSelectionState()
        selection.start()
        selection.selectedItems = Set(items.map(\.id))
        return selection
    }

    private func bar(
        _ selection: CardListSelectionState, shown: [CollectionItem],
        exportFile: Binding<ExportActivityItem?> = .constant(nil), onDelete: @escaping () -> Void = {}
    ) -> CardSelectionActionBar {
        CardSelectionActionBar(
            selection: selection, shown: shown, exportName: "Binder", exportFile: exportFile,
            onToggleFoil: {}, onDelete: onDelete
        )
    }

    private func checkTransfers(of bar: CardSelectionActionBar, expecting title: String) throws {
        for (button, operation) in [("Copy…", CardTransferOperation.copy), ("Move…", .move)] {
            try bar.inspect().find(button: button).tap()
            let request = try XCTUnwrap(bar.selection.transferRequest)
            XCTAssertEqual(request.operation, operation)
            XCTAssertEqual(request.items.map(\.title), [title])
            XCTAssertTrue(request.isBulk)
            XCTAssertTrue(bar.selection.isSelecting)
        }
        bar.selection.transferRequest = nil
    }
}
