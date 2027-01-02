#if DEBUG
import SwiftData
import XCTest
@testable import MTGScannerKit

@MainActor
final class UITestSessionTests: XCTestCase {
    private let runID = UUID()

    func testFreshResetsSavedDataAndPreferences() throws {
        defer { try? UITestSession.cleanup(runID: runID) }
        try changeSavedFinish()
        let fresh = try UITestSession(runID: runID, mode: .fresh)
        let items = try fresh.container.mainContext.fetch(FetchDescriptor<CollectionItem>())
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.title, "Lightning Bolt")
        XCTAssertEqual(items.first?.foil, false)
        XCTAssertFalse(fresh.appModel.sendsExactPrintings)
        XCTAssertTrue(fresh.appModel.corrections.isEmpty)
    }

    func testResumeRetainsSavedDataAndPreferences() throws {
        defer { try? UITestSession.cleanup(runID: runID) }
        let id = try changeSavedFinish()
        let resumed = try UITestSession(runID: runID, mode: .resume)
        let items = try resumed.container.mainContext.fetch(FetchDescriptor<CollectionItem>())
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.id, id)
        XCTAssertEqual(items.first?.foil, true)
        XCTAssertTrue(resumed.appModel.sendsExactPrintings)
        XCTAssertEqual(resumed.appModel.corrections[id]?.foil, true)
    }

    func testRunIdentifiersIsolateStoresPreferencesAndCleanup() throws {
        defer { try? UITestSession.cleanup(runID: runID) }
        let otherID = UUID()
        defer { try? UITestSession.cleanup(runID: otherID) }
        let originalID = try changeSavedFinish()
        let other = try UITestSession(runID: otherID, mode: .fresh)
        XCTAssertEqual(try other.container.mainContext.fetch(FetchDescriptor<CollectionItem>()).first?.foil, false)
        XCTAssertFalse(other.appModel.sendsExactPrintings)
        XCTAssertTrue(other.appModel.corrections.isEmpty)
        try UITestSession.cleanup(runID: otherID)
        XCTAssertThrowsError(try UITestSession(runID: otherID, mode: .resume))
        let resumed = try UITestSession(runID: runID, mode: .resume)
        let item = try XCTUnwrap(resumed.container.mainContext.fetch(FetchDescriptor<CollectionItem>()).first)
        XCTAssertEqual(item.id, originalID)
        XCTAssertTrue(item.foil)
        XCTAssertTrue(resumed.appModel.sendsExactPrintings)
    }

    func testResumeWithoutFreshStoreFailsInsteadOfSeeding() {
        XCTAssertThrowsError(try UITestSession(runID: runID, mode: .resume))
    }

    func testScanPicturePersistsInIsolatedTestStore() throws {
        defer { try? UITestSession.cleanup(runID: runID) }
        let (_, sample) = try resultFixture()
        do {
            let session = try UITestSession(runID: runID, mode: .fresh)
            session.container.mainContext.insert(CardItemSnapshot(sample).makeItem())
            try session.container.mainContext.save()
        }
        let resumed = try UITestSession(runID: runID, mode: .resume)
        let items = try resumed.container.mainContext.fetch(FetchDescriptor<CollectionItem>())
        XCTAssertEqual(items.first { $0.title == sample.title }?.resultScanJPEG, sample.resultScanJPEG)
    }

    func testTheSavedCardHasPricesInBothFinishes() async throws {
        defer { try? UITestSession.cleanup(runID: runID) }
        let session = try UITestSession(runID: runID, mode: .fresh)
        await session.appModel.updatePrices()
        let item = try XCTUnwrap(session.container.mainContext.fetch(FetchDescriptor<CollectionItem>()).first)
        for finish in [CardFinish.nonFoil, .foil] {
            let price = try await session.appModel.fetchPrice(scryfallId: item.scryfallId, finish: finish)
            XCTAssertNotNil(price?.priceRetail)
        }
    }

    @discardableResult
    private func changeSavedFinish() throws -> UUID {
        let session = try UITestSession(runID: runID, mode: .fresh)
        let item = try XCTUnwrap(session.container.mainContext.fetch(FetchDescriptor<CollectionItem>()).first)
        let draft = CardEditDraft(card: item.toRecognizedCard())
        draft.isFoil = true
        XCTAssertTrue(draft.save(item: item, context: session.container.mainContext, merge: false))
        session.appModel.sendsExactPrintings = true
        session.appModel.saveCorrection(CardCorrection(from: item.toRecognizedCard()))
        return item.id
    }
}
#endif
