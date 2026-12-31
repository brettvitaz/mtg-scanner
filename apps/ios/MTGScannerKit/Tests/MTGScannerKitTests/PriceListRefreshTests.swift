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

    func testANewListWithTheSameDateStillRefreshes() async throws {
        try await checkRefresh(newList: .newerSameDate) { _, _ in AnyView(ResultsView()) }
        try await checkRefresh(newList: .newerSameDate) { item, _ in
            AnyView(NavigationStack { CardDetailView(card: item.toRecognizedCard()) })
        }
    }

    // MARK: - Server requests that finish after the first download

    func testALateServerFailureKeepsTheDownloadedPrice() async throws {
        try await checkLateAnswer(.failure(URLError(.cannotConnectToHost)))
    }

    func testALateServerPriceDoesNotReplaceTheDownloadedOne() async throws {
        try await checkLateAnswer(.success(Data(#"{"price_retail":"9.00","price_buy":"8.00","qty_buying":1}"#.utf8)))
    }

    private func checkLateAnswer(_ answer: Result<Data, URLError>) async throws {
        URLProtocol.registerClass(HeldPriceRequest.self)
        defer { URLProtocol.unregisterClass(HeldPriceRequest.self); HeldPriceRequest.held.reset() }
        let site = FakePriceSite()
        let store = CardKingdomPriceStore(directory: directory) { try await site.fetch($0) }
        let model = try makeModel(store: store)
        model.apiBaseURL = "https://\(HeldPriceRequest.host)"
        model.selectTab(.results)
        let item = CollectionItem(title: "Lightning Bolt", edition: "Magic 2010", scryfallId: bolt)
        let detail = CardDetailViewModel(card: item.toRecognizedCard(), cropImage: nil)
        let opening = Task { await detail.loadPrice(using: model) }
        let listing = Task { await model.refreshPrice(for: item) }
        try await waitForScanCount { HeldPriceRequest.held.count == 2 }

        await model.updatePrices()
        await detail.loadPrice(using: model)
        await model.refreshPrice(for: item)
        XCTAssertEqual(detail.cardPrice?.priceRetail, "1.50")
        HeldPriceRequest.held.answerAll(answer)
        await opening.value
        await listing.value
        XCTAssertEqual(detail.cardPrice?.priceRetail, "1.50")
        XCTAssertEqual(item.priceRetail, "1.50")
        XCTAssertFalse(detail.isLoadingPrice)
    }

    private func checkRefresh(
        newList: FakePriceSite.Answer = .newer, _ content: (CollectionItem, ModelContext) -> AnyView
    ) async throws {
        try? FileManager.default.removeItem(at: directory)
        let (model, site) = try await makeModel()
        await site.answer(newList)
        // The camera tab holds back the download, so the model learns only the saved list's date.
        model.selectTab(.table)
        await model.updatePrices()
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
        return (try makeModel(store: store), site)
    }

    private func makeModel(store: CardKingdomPriceStore) throws -> AppModel {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        return AppModel(feedbackUploader: RecognitionFeedbackUploader(), preferences: defaults, priceStore: store)
    }

    private func show(_ view: some View, model: AppModel, context: ModelContext) -> UIWindow {
        makeScanCountWindow(view: view.environment(model).environment(\.modelContext, context))
    }
}

/// Holds price requests to the server until the test answers them.
private final class HeldPriceRequest: URLProtocol, @unchecked Sendable {
    static let host = "held-pricing.test"
    static let held = HeldRequests()

    override static func canInit(with request: URLRequest) -> Bool { request.url?.host == host }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { Self.held.add(self) }
    override func stopLoading() {}

    func answer(_ result: Result<Data, URLError>) {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else { return }
        switch result {
        case .success(let data):
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}

private final class HeldRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var requests = [HeldPriceRequest]()

    var count: Int { lock.withLock { requests.count } }
    func add(_ request: HeldPriceRequest) { lock.withLock { requests.append(request) } }
    func reset() { lock.withLock { requests = [] } }
    func answerAll(_ result: Result<Data, URLError>) { lock.withLock { requests }.forEach { $0.answer(result) } }
}
