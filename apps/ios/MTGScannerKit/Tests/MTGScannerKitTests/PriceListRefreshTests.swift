import SwiftData
import SwiftUI
import XCTest
@testable import MTGScannerKit

/// Each test starts with a two-day-old price list on the phone and a newer one on Card Kingdom's site.
@MainActor
final class PriceListRefreshTests: XCTestCase {
    private let bolt = "e3285e6b-3e79-4d7c-bf96-d920f973b122"
    private let directory = FileManager.default.temporaryDirectory.appending(path: "prices-\(UUID())")
    private let suiteName = "prices-\(UUID())"

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    func testNoDownloadStartsWhileACameraTabIsOpen() async throws {
        let (model, site) = try await makeModel()
        for tab in [AppTab.table, .station] {
            model.selectTab(tab)
            await model.updatePrices()
            let requests = await site.requests.count
            XCTAssertEqual(requests, 1, "\(tab)")
            XCTAssertNotNil(model.pricesUpdatedAt, "The saved list's age still shows")
        }
        model.selectTab(.library)
        await model.updatePrices()
        let requests = await site.requests.count
        XCTAssertEqual(requests, 2)
    }

    func testLeavingTheCameraStartsTheDownload() async throws {
        let (model, site) = try await makeModel()
        let context = try makeScanCountContext()
        let root = RootTabView { _, _ in AnyView(EmptyView()) }
        let window = show(root, model: model, context: context)
        defer { closeScanCountWindow(window) }
        try await waitForScanCount { model.pricesUpdatedAt != nil }
        let saved = model.pricesUpdatedAt
        model.selectTab(.settings)
        try await waitForScanCount { model.pricesUpdatedAt != saved }
        let requests = await site.requests.count
        XCTAssertEqual(requests, 2)
    }

    func testAnOpenListShowsTheNewPricesAfterADownload() async throws {
        try await checkRefresh { _, _ in AnyView(ResultsView()) }
        try await checkRefresh { item, context in
            let collection = CardCollection(name: "Binder")
            context.insert(collection)
            item.collection = collection
            return AnyView(NavigationStack { CollectionDetailView(collection: collection) })
        }
        try await checkRefresh { item, context in
            let deck = Deck(name: "Burn")
            context.insert(deck)
            item.deck = deck
            return AnyView(NavigationStack { DeckDetailView(deck: deck) })
        }
    }

    func testAnOpenCardShowsTheNewPriceAfterADownload() async throws {
        try await checkRefresh { item, _ in
            AnyView(NavigationStack { CardDetailView(card: item.toRecognizedCard()) })
        }
    }

    private func checkRefresh(_ content: (CollectionItem, ModelContext) -> AnyView) async throws {
        try? FileManager.default.removeItem(at: directory)
        let (model, _) = try await makeModel()
        model.selectTab(.results)
        let context = try makeScanCountContext()
        let item = CollectionItem(title: "Lightning Bolt", edition: "Magic 2010", scryfallId: bolt)
        context.insert(item)
        let view = content(item, context)
        try context.save()
        let window = show(view, model: model, context: context)
        defer { closeScanCountWindow(window) }
        try await waitForScanCount { item.priceRetail == "1.50" }
        await model.updatePrices()
        try await waitForScanCount { item.priceRetail == "2.50" }
    }

    private func makeModel() async throws -> (AppModel, FakePriceSite) {
        let site = FakePriceSite()
        let store = CardKingdomPriceStore(directory: directory) { try await site.fetch($0) }
        await store.updateIfNeeded(now: .now.addingTimeInterval(-48 * 3600))
        await site.answer(.newer)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let model = AppModel(
            feedbackUploader: RecognitionFeedbackUploader(), preferences: defaults, priceStore: store)
        return (model, site)
    }

    private func show(_ view: some View, model: AppModel, context: ModelContext) -> UIWindow {
        makeScanCountWindow(view: view.environment(model).environment(\.modelContext, context))
    }
}
