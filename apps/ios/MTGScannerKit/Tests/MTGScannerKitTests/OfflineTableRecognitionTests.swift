#if DEBUG
import SwiftData
import UIKit
import XCTest
@testable import MTGScannerKit

@MainActor
final class OfflineTableRecognitionTests: XCTestCase {
    func testTablePhotosUseOptInForEveryCard() async throws {
        let table = try makeTable(crops: 2) { _, automatic in
            XCTAssertFalse(automatic, "A photo taken by hand is never dropped")
            return RecognizedCard(title: "Lightning Bolt", confidence: 0.98)
        }
        await table.scan.enqueueCapturedImage(try makePayload(), cropEnabled: true)
        let titles = try await table.titles()
        XCTAssertEqual(titles, ["Lightning Bolt", "Lightning Bolt"])
        XCTAssertNil(table.queue.problem)
    }

    func testOnDeviceRecognitionAlwaysSeparatesCards() async throws {
        let table = try makeTable(crops: 4) { _, _ in RecognizedCard(title: "Lightning Bolt", confidence: 0.98) }
        await table.scan.enqueueCapturedImage(try makePayload(), cropEnabled: false)
        let titles = try await table.titles()
        XCTAssertEqual(titles.count, 4)
    }

    func testTablePhotoWithoutACardSaysWhy() async throws {
        let table = try makeTable(crops: 0) { _, _ in
            XCTFail("There is no card to recognize")
            return RecognizedCard()
        }
        await table.scan.enqueueCapturedImage(try makePayload(), cropEnabled: true)
        let titles = try await table.titles()
        XCTAssertEqual(titles, ["Unknown"])
        XCTAssertTrue(try XCTUnwrap(table.queue.problem).contains("No card found"))
        XCTAssertEqual(table.model.newlyScannedCardCount, 1, "Results still counts the saved photo")
        XCTAssertTrue(table.scan.identifiedCardsViewModel.recentCards.isEmpty, "The small note already says it")
    }

    func testACardThatWasFoundButNotRecognizedIsStillAnnounced() async throws {
        let table = try makeTable(crops: 1) { _, _ in RecognizedCard(notes: "Not in the card data. Check the card.") }
        await table.scan.enqueueCapturedImage(try makePayload(), cropEnabled: true)
        _ = try await table.titles()
        XCTAssertEqual(table.scan.identifiedCardsViewModel.recentCards.map(\.title), ["Unknown Card"])
        XCTAssertEqual(table.model.newlyScannedCardCount, 1)
    }

    func testLocalFailureSaysWhy() async throws {
        let table = try makeTable(crops: 1) { _, _ in throw OfflineError.missingAssets }
        await table.scan.enqueueCapturedImage(try makePayload(), cropEnabled: true)
        let titles = try await table.titles()
        XCTAssertEqual(titles, ["Unknown"])
        let reason = try XCTUnwrap(OfflineError.missingAssets.errorDescription)
        XCTAssertTrue(try XCTUnwrap(table.queue.problem).contains(reason))
    }

    func testAnotherCardInThePhotoDoesNotHideAFailure() async throws {
        let attempts = Attempts()
        let table = try makeTable(crops: 2) { _, _ in
            guard await attempts.next() > 1 else { throw OfflineError.missingAssets }
            return RecognizedCard(title: "Lightning Bolt", confidence: 0.98)
        }
        table.queue.maxConcurrent = 1
        await table.scan.enqueueCapturedImage(try makePayload(), cropEnabled: true)
        let titles = try await table.titles()
        XCTAssertEqual(Set(titles), ["Unknown", "Lightning Bolt"])
        XCTAssertNotNil(table.queue.problem, "The Unknown card in Results is still explained")

        await table.scan.enqueueCapturedImage(try makePayload(), cropEnabled: true)
        _ = try await table.titles()
        XCTAssertNil(table.queue.problem, "A later photo that works clears it")
    }

    func testALocalFailureGoesAwayByItselfAndStaysInResults() async throws {
        let table = try makeTable(crops: 1) { _, _ in throw OfflineError.missingAssets }
        table.queue.problemDuration = .milliseconds(300)
        var wasShown = false
        table.queue.onProblem = { [unowned queue = table.queue] _ in wasShown = queue.showsProblem }
        await table.scan.enqueueCapturedImage(try makePayload(), cropEnabled: true)
        for _ in 0..<500 where !wasShown || table.queue.showsProblem { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(wasShown)
        XCTAssertFalse(table.queue.showsProblem)
        XCTAssertNil(table.queue.problem, "Nothing failed that could be retried")
        let titles = try await table.titles()
        XCTAssertEqual(titles, ["Unknown"])
    }

    private actor Attempts {
        private var count = 0

        func next() -> Int {
            count += 1
            return count
        }
    }

    private struct Table {
        let scan: AutoScanViewModel
        let queue: RecognitionQueue
        let container: ModelContainer
        let model: AppModel

        @MainActor
        func titles() async throws -> [String] {
            for _ in 0..<300 where queue.pendingCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
            return try container.mainContext.fetch(FetchDescriptor<CollectionItem>()).map(\.title)
        }
    }

    /// A Table scanner with on-device recognition turned on. `crops` is how many cards the photo splits into.
    private func makeTable(
        crops: Int,
        recognize: @escaping @Sendable (Data, Bool) async throws -> RecognizedCard
    ) throws -> Table {
        let name = "offline-table-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        let model = AppModel(preferences: defaults)
        model.debugOfflineStationRecognition = true
        let queue = makeQueue(offline: recognize)
        let scan = AutoScanViewModel(
            recognitionQueue: queue,
            cropImage: { image, hint in
                XCTAssertNil(hint, "The cropper looks for the cards itself")
                return CardCropResult(crops: Array(repeating: image, count: crops), detectedCount: crops)
            }
        )
        let container = try makeContainer()
        scan.appModel = model
        scan.modelContext = container.mainContext
        return Table(scan: scan, queue: queue, container: container, model: model)
    }

    private func makeQueue(
        offline: @escaping @Sendable (Data, Bool) async throws -> RecognizedCard
    ) -> RecognitionQueue {
        RecognitionQueue(
            recognize: { _, _, _, _ in XCTFail("Unexpected remote single request"); return .sample },
            recognizeBatch: { _, _, _ in XCTFail("Unexpected remote batch request"); return .sample },
            recognizeOffline: { OfflineScan(card: try await offline($0, $1)) }
        )
    }

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: CollectionItem.self, CardCollection.self, Deck.self, RecognitionFeedbackEvent.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func makePayload(width: CGFloat = 24) throws -> RecognitionImagePayload {
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: 32)).image { _ in }
        return try XCTUnwrap(RecognitionImagePayload.generatedJPEG(from: image))
    }
}
#endif
