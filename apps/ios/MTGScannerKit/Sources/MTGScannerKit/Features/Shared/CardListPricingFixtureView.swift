#if DEBUG
import SwiftData
import SwiftUI

/// Fixture routes for totals and CK availability using the production list screens.
public struct CardListPricingFixtureView: View {
    @State private var filterState = CardFilterState()
    private let priceEditor: PriceFilterEditor?
    private let fixtureItems: [CollectionItem]
    private let route: String
    private let collection = CardCollection(name: "Trade Binder")
    private let deck = Deck(name: "Commander Deck")
    private let appModel = AppModel()
    private let libraryViewModel = LibraryViewModel()
    private let container: ModelContainer?
    private let setupError: String?

    public init(route: String) {
        self.route = route
        let state = CardFilterState()
        state.lowConfidenceOnly = route == "confidence-filter"
        _filterState = State(initialValue: state)
        priceEditor = Self.makePriceEditor(route: route, state: state)
        fixtureItems = Self.items(for: route)
        do {
            let container = try ModelContainer(
                for: CollectionItem.self, CardCollection.self, Deck.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true)
            )
            container.mainContext.insert(collection)
            container.mainContext.insert(deck)
            for item in fixtureItems {
                if [
                    "pricing-collection", "undo-collection", "card-row-list", "selection-collection"
                ].contains(route) {
                    item.collection = collection
                }
                if ["pricing-deck", "undo-deck", "selection-deck"].contains(route) { item.deck = deck }
                container.mainContext.insert(item)
            }
            try container.mainContext.save()
            if route.hasPrefix("undo-") {
                let scope: CardDeleteUndoScope = route == "undo-collection" ? .collection(collection.id)
                    : route == "undo-deck" ? .deck(deck.id) : .results
                let count = route == "undo-empty" ? fixtureItems.count : route == "undo-bulk" ? 2 : 1
                let deleted = Array(fixtureItems.prefix(count))
                appModel.deleteUndo.register(deleted, in: scope)
                for item in deleted { container.mainContext.delete(item) }
                try container.mainContext.save()
            }
            appModel.modelContext = container.mainContext
            libraryViewModel.modelContext = container.mainContext
            self.container = container
            FixtureStores.keep(container)
            setupError = nil
        } catch {
            container = nil
            setupError = error.localizedDescription
        }
    }

    private static func makePriceEditor(route: String, state: CardFilterState) -> PriceFilterEditor? {
        guard ["pricing-filter-editing", "pricing-filter-invalid"].contains(route) else { return nil }
        state.priceRetailMin = 12.5
        let editor = PriceFilterEditor(filterState: state)
        editor.drafts[.minRetail] = route == "pricing-filter-invalid" ? "1.2.3" : ".50"
        if route == "pricing-filter-invalid" { editor.commit(.minRetail) }
        editor.move(to: .minRetail)
        return editor
    }

    public var body: some View {
        if let container {
            content.modelContainer(container).environment(appModel).environment(libraryViewModel)
                .environment(\.undoSelectedTab, route == "undo-collection" || route == "undo-deck"
                    ? AppTab.library.rawValue : AppTab.results.rawValue)
        } else {
            Text(setupError ?? "Unable to load pricing fixture.")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch route {
        case "pricing-collection", "undo-collection", "card-row-list":
            NavigationStack { CollectionDetailView(collection: collection) }
        case "pricing-deck", "undo-deck": NavigationStack { DeckDetailView(deck: deck) }
        case "selection-results", "selection-collection", "selection-deck":
            RootTabView().task { appModel.shouldShowResults = true }
        case "send-card-kingdom":
            NavigationStack {
                CardKingdomSendView(
                    list: CardKingdomCardList(items: fixtureItems),
                    allowsExactPrinting: appModel.sendsExactPrintings
                )
            }
        case "undo-navigation":
            RootTabView().task { appModel.shouldShowResults = true }
        case "card-row-preview":
            GeometryReader { geometry in
                let size = CardRowPreview.size(in: geometry.size)
                CardRowPreview(item: fixtureItems[0])
                    .frame(width: size.width, height: size.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.dsBackground)
            }
        case "pricing-filter", "pricing-filter-editing", "pricing-filter-invalid", "confidence-filter":
            FilterSheet(filterState: filterState, items: fixtureItems, priceEditor: priceEditor)
        default: ResultsView()
        }
    }

    private static func items(for route: String) -> [CollectionItem] {
        if route.hasPrefix("selection-") { return selectionItems() }
        if route.hasPrefix("card-row-") { return previewItems() }
        let items = items(large: route == "pricing-large")
        if route.hasPrefix("confidence-") {
            for item in items.prefix(2) { item.isPrintingUncertain = true }
        }
        return items
    }

    private static func selectionItems() -> [CollectionItem] {
        (1...30).map { index in
            CollectionItem(
                title: "Card \(index): A long card name for selection layout checks",
                edition: "Commander 2017", setCode: "C17", collectorNumber: String(index),
                foil: index.isMultiple(of: 3), rarity: "rare",
                imageUrl: "https://fixtures.invalid/card-preview.jpg",
                priceRetail: "$34.99", priceBuy: "$28.00", quantity: index.isMultiple(of: 2) ? 2 : 1
            )
        }
    }

    private static func previewItems() -> [CollectionItem] {
        [
            CollectionItem(title: "Teferi’s Protection", edition: "Commander 2017", setCode: "C17",
                           collectorNumber: "8", foil: true, rarity: "rare",
                           imageUrl: "https://fixtures.invalid/card-preview.jpg",
                           priceRetail: "$34.99", priceBuy: "$28.00", quantity: 2),
            CollectionItem(title: "A very long card name to check wrapping without artwork",
                           edition: "A long edition name for preview layout checks", quantity: 1)
        ]
    }

    private static func items(large: Bool) -> [CollectionItem] {
        [
            CollectionItem(title: "Sheoldred, the Apocalypse", edition: "Dominaria United", setCode: "DMU",
                           rarity: "mythic", priceRetail: large ? "$123,456.78" : "$34.99",
                           priceBuy: large ? "$98,765.43" : "$28.00", qtyBuying: 12, quantity: 4),
            CollectionItem(title: "The One Ring", edition: "The Lord of the Rings", setCode: "LTR", foil: true,
                           rarity: "rare", priceRetail: "$12.45", priceBuy: "$9.10", qtyBuying: 0),
            CollectionItem(title: "Counterspell", edition: "Magic 2014", setCode: "M14", rarity: "uncommon",
                           priceRetail: "$1.20", priceBuy: "$0.80", qtyBuying: 5, quantity: 2),
            CollectionItem(title: "Island", edition: "Foundations", setCode: "FDN", rarity: "common",
                           priceRetail: "$0.15")
        ]
    }
}
#endif
