import XCTest
@testable import MTGScannerKit

final class CardKingdomPriceStoreTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "/")
    private let start = Date(timeIntervalSince1970: 1_798_621_200)
    private let bolt = "e3285e6b-3e79-4d7c-bf96-d920f973b122"

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appending(path: "prices-\(UUID())")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    func testADownloadGivesBothFinishesTheirOwnPrices() async throws {
        let store = makeStore(FakePriceSite())
        await store.updateIfNeeded(now: start)
        let plain = try await store.price(scryfallId: bolt.uppercased(), finish: .nonFoil)
        XCTAssertEqual(plain, CardPrice(
            priceRetail: "1.50", qtyRetail: 8, priceBuy: "0.50", qtyBuying: 4,
            url: "https://www.cardkingdom.com/mtg/magic-2010/lightning-bolt"))
        let foil = try await store.price(scryfallId: bolt, finish: .foil)
        XCTAssertEqual(foil?.priceRetail, "3.00")
        let unknown = try await store.price(scryfallId: UUID().uuidString, finish: .nonFoil)
        XCTAssertNil(unknown)
    }

    func testAnEtchedProductHasItsOwnPriceEvenWhenItIsNotMarkedAsFoil() async throws {
        let store = makeStore(FakePriceSite())
        await store.updateIfNeeded(now: start)
        for (finish, expected) in [(CardFinish.nonFoil, "2.79"), (.foil, "5.99"), (.etched, "5.49")] {
            let price = try await store.price(scryfallId: "storm", finish: finish)
            XCTAssertEqual(price?.priceRetail, expected, finish.title)
        }
        let etchedOnly = try await store.price(scryfallId: "etched-only", finish: .foil)
        XCTAssertEqual(etchedOnly?.priceRetail, "1.49", "Saved as foil, because it comes in no other finish")
        let missing = try await store.price(scryfallId: bolt, finish: .etched)
        XCTAssertNil(missing, "The ordinary foil price would be wrong")
    }

    func testTheAgeComesFromTheFileAndNotFromTheDownload() async {
        let store = makeStore(FakePriceSite())
        await store.updateIfNeeded(now: start)
        let updated = await store.updatedAt
        XCTAssertEqual(updated, Date(timeIntervalSince1970: 1_798_621_862))
    }

    func testDownloadsRunOnAnyConnectionOnceADayButNotInLowDataMode() async {
        let site = FakePriceSite()
        let store = makeStore(site)
        await store.updateIfNeeded(now: start)
        await store.updateIfNeeded(now: start.addingTimeInterval(23 * 3600))
        let requests = await site.requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.allowsCellularAccess, true)
        XCTAssertEqual(requests.first?.allowsExpensiveNetworkAccess, true)
        XCTAssertEqual(requests.first?.allowsConstrainedNetworkAccess, false)
    }

    @MainActor
    func testTheSettingLimitsDownloadsToWiFi() async throws {
        let name = "prices-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertFalse(AppModel(preferences: defaults, priceStore: nil).downloadsPricesOnlyOnWiFi)
        for onlyOnWiFi in [true, false] {
            let site = FakePriceSite()
            let folder = directory.appending(path: "\(onlyOnWiFi)")
            let store = CardKingdomPriceStore(directory: folder) { try await site.fetch($0) }
            AppModel(preferences: defaults, priceStore: nil).downloadsPricesOnlyOnWiFi = onlyOnWiFi
            await AppModel(preferences: defaults, priceStore: store).updatePrices()
            let request = await site.requests.first
            XCTAssertEqual(request?.allowsCellularAccess, !onlyOnWiFi)
            XCTAssertEqual(request?.allowsExpensiveNetworkAccess, !onlyOnWiFi, "Also hotspots")
            XCTAssertEqual(request?.allowsConstrainedNetworkAccess, false)
        }
    }

    func testAnUnchangedFileIsNotDownloadedAgain() async throws {
        let site = FakePriceSite()
        await makeStore(site).updateIfNeeded(now: start)
        await site.answer(.unchanged)
        let store = makeStore(site)
        await store.updateIfNeeded(now: start.addingTimeInterval(25 * 3600))
        await store.updateIfNeeded(now: start.addingTimeInterval(26 * 3600))
        let requests = await site.requests
        XCTAssertEqual(requests.count, 2, "An unchanged file counts as that day's check")
        XCTAssertEqual(requests.last?.value(forHTTPHeaderField: "If-None-Match"), "\"one\"")
        let price = try await store.price(scryfallId: bolt, finish: .nonFoil)
        XCTAssertEqual(price?.priceRetail, "1.50")
    }

    func testTheLastCopyStaysWhenAnUpdateFails() async throws {
        let site = FakePriceSite()
        await makeStore(site).updateIfNeeded(now: start)
        for (day, answer) in [FakePriceSite.Answer.offline, .blocked, .garbage, .empty].enumerated() {
            await site.answer(answer)
            let store = makeStore(site)
            await store.updateIfNeeded(now: start.addingTimeInterval(Double(day + 1) * 48 * 3600))
            let count = await site.requests.count
            XCTAssertEqual(count, day + 2, "\(answer)")
            let price = try await store.price(scryfallId: bolt, finish: .nonFoil)
            XCTAssertEqual(price?.priceRetail, "1.50", "\(answer)")
        }
    }

    func testAFailedUpdateIsNotRepeatedRightAway() async {
        let site = FakePriceSite()
        await site.answer(.offline)
        let store = makeStore(site)
        await store.updateIfNeeded(now: start)
        await store.updateIfNeeded(now: start.addingTimeInterval(60))
        var count = await site.requests.count
        XCTAssertEqual(count, 1)
        await store.updateIfNeeded(now: start.addingTimeInterval(3600))
        count = await site.requests.count
        XCTAssertEqual(count, 2)
    }

    func testTurningOffWiFiOnlyEndsTheWaitAfterAFailure() async {
        let site = FakePriceSite()
        await site.answer(.offline)
        let store = makeStore(site)
        for (onlyOnWiFi, seconds, expected) in [(true, 0.0, 1), (true, 60, 1), (false, 120, 2), (false, 180, 2)] {
            await store.updateIfNeeded(onlyOnWiFi: onlyOnWiFi, now: start.addingTimeInterval(seconds))
            let count = await site.requests.count
            XCTAssertEqual(count, expected, "After \(seconds) seconds")
        }
    }

    func testAnUnreadableListIsNotDownloadedAgainForADayEvenAfterARestart() async throws {
        for hasOldList in [false, true] {
            let site = FakePriceSite()
            let folder = directory.appending(path: "\(hasOldList)")
            let makeStore = { CardKingdomPriceStore(directory: folder) { try await site.fetch($0) } }
            if hasOldList { await makeStore().updateIfNeeded(now: start.addingTimeInterval(-48 * 3600)) }
            await site.answer(.garbage)
            let before = await site.requests.count
            let store = makeStore()
            await store.updateIfNeeded(onlyOnWiFi: true, now: start)
            await store.updateIfNeeded(now: start.addingTimeInterval(3600))
            await makeStore().updateIfNeeded(now: start.addingTimeInterval(23 * 3600))
            var count = await site.requests.count
            XCTAssertEqual(count, before + 1, "Old list: \(hasOldList)")
            await site.answer(.newer)
            let later = makeStore()
            await later.updateIfNeeded(now: start.addingTimeInterval(25 * 3600))
            count = await site.requests.count
            XCTAssertEqual(count, before + 2, "Old list: \(hasOldList)")
            let price = try await later.price(scryfallId: bolt, finish: .nonFoil)
            XCTAssertEqual(price?.priceRetail, "2.50")
        }
    }

    @MainActor
    func testTheAppUsesTheLocalPricesAndNeverAnotherPrintingsPrice() async throws {
        let store = makeStore(FakePriceSite())
        let name = "prices-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = AppModel(preferences: defaults, priceStore: store)
        XCTAssertNil(model.pricesUpdatedAt)
        model.selectTab(.results)
        await model.updatePrices()
        XCTAssertNotNil(model.pricesUpdatedAt)
        let price = try await model.fetchPrice(scryfallId: bolt, finish: .foil)
        XCTAssertEqual(price?.priceRetail, "3.00")
        let unknownPrinting = try await model.fetchPrice(scryfallId: nil, finish: .nonFoil)
        XCTAssertEqual(unknownPrinting, .unlisted, "A card without a known printing has no price")

        let item = CollectionItem(
            title: "Gone", edition: "", scryfallId: UUID().uuidString, priceRetail: "9.00", priceBuy: "4.00",
            qtyBuying: 2)
        await model.refreshPrice(for: item)
        XCTAssertNil(item.priceRetail, "An old price must not stay under the new list's date")
        XCTAssertNil(item.priceBuy)
        XCTAssertNil(item.qtyBuying)
    }

    private func makeStore(_ site: FakePriceSite) -> CardKingdomPriceStore {
        CardKingdomPriceStore(directory: directory) { try await site.fetch($0) }
    }
}

actor FakePriceSite {
    enum Answer { case file, newer, newerSameDate, unchanged, offline, blocked, garbage, empty }

    private(set) var requests = [URLRequest]()
    private var answer = Answer.file
    private var isHeld = false

    func answer(_ answer: Answer) { self.answer = answer }

    /// While held, a download has started but doesn't finish.
    func hold(_ isHeld: Bool) { self.isHeld = isHeld }

    func fetch(_ request: URLRequest) async throws -> (URL, URLResponse) {
        requests.append(request)
        while isHeld { try await Task.sleep(for: .milliseconds(10)) }
        switch answer {
        case .file: return try respond(200, Self.catalog)
        case .newer: return try respond(200, Self.newCatalog, modified: "Thu, 31 Dec 2026 09:11:02 GMT")
        case .newerSameDate: return try respond(200, Self.newCatalog)
        case .unchanged: return try respond(304, "")
        case .offline: throw URLError(.notConnectedToInternet)
        case .blocked: return try respond(403, "<html></html>")
        case .garbage: return try respond(200, "<html></html>")
        case .empty: return try respond(200, #"{"meta":{},"data":[]}"#)
        }
    }

    private func respond(
        _ status: Int, _ body: String, modified: String = "Wed, 30 Dec 2026 09:11:02 GMT"
    ) throws -> (URL, URLResponse) {
        let file = FileManager.default.temporaryDirectory.appending(path: "price-file-\(UUID())")
        try Data(body.utf8).write(to: file)
        let url = CardKingdomPriceStore.source
        let headers = ["Etag": "\"one\"", "Last-Modified": modified]
        guard let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: nil, headerFields: headers
        ) else { throw URLError(.badServerResponse) }
        return (file, response)
    }

    private static let newCatalog = catalog.replacingOccurrences(of: "1.50", with: "2.50")

    /// The second Lightning Bolt shares its Scryfall ID with the first, as some variations do.
    private static let catalog = """
    {"meta":{"created_at":"2026-12-30 01:11:02","base_url":"https://www.cardkingdom.com/"},"data":[
    {"id":1,"scryfall_id":"e3285e6b-3e79-4d7c-bf96-d920f973b122","url":"mtg/magic-2010/lightning-bolt",
     "name":"Lightning Bolt","is_foil":"false","price_retail":"1.50","qty_retail":8,"price_buy":"0.50","qty_buying":4},
    {"id":2,"scryfall_id":"e3285e6b-3e79-4d7c-bf96-d920f973b122","url":"mtg/magic-2010/lightning-bolt-b",
     "name":"Lightning Bolt","is_foil":"false","price_retail":"9.00","qty_retail":1,"price_buy":"5.00","qty_buying":1},
    {"id":3,"scryfall_id":"e3285e6b-3e79-4d7c-bf96-d920f973b122","url":"mtg/magic-2010/lightning-bolt-foil",
     "name":"Lightning Bolt","is_foil":"true","price_retail":"3.00","qty_retail":0,"price_buy":"1.00","qty_buying":0},
    {"id":4,"scryfall_id":null,"url":"mtg/art-card","name":"Art Card","is_foil":"false","price_retail":"0.35"},
    {"id":5,"scryfall_id":"storm","url":"mtg/archive/storm-foil-etched","name":"Storm","is_foil":"false",
     "price_retail":"5.49"},
    {"id":6,"scryfall_id":"storm","url":"mtg/archive/storm","name":"Storm","is_foil":"false","price_retail":"2.79"},
    {"id":7,"scryfall_id":"storm","url":"mtg/archive/storm-foil","name":"Storm","is_foil":"true",
     "price_retail":"5.99"},
    {"id":8,"scryfall_id":"etched-only","url":"mtg/retro/coatl-foil-etched-retro-frame","name":"Coatl",
     "is_foil":"true","price_retail":"1.49"},
    {"id":"broken"}
    ]}
    """
}
