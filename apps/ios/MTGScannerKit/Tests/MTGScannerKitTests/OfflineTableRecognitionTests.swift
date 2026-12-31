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

    func testEveryCardTheModelFindsIsRecognizedWhenCroppingSeparatesFewer() async throws {
        // Measured on a photo of four cards: the cropper separated one of them, the card model found all four.
        let boxes = [0.0, 0.25, 0.5, 0.75].map { CGRect(x: $0, y: 0.3, width: 0.2, height: 0.3) }
        let table = try makeTable(crops: 1, boxes: boxes) { _, _ in
            RecognizedCard(title: "Lightning Bolt", confidence: 0.98)
        }
        await table.scan.enqueueCapturedImage(try makePayload(), cropEnabled: true)
        let titles = try await table.titles()
        XCTAssertEqual(titles.count, 4)
    }

    func testTablePhotoWithoutSeparateCardsUsesTheCardModel() async throws {
        for cropEnabled in [true, false] {
            let table = try makeTable(crops: 0, boxes: [CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.6)]) { _, _ in
                RecognizedCard(title: "Lightning Bolt", confidence: 0.98)
            }
            await table.scan.enqueueCapturedImage(try makePayload(), cropEnabled: cropEnabled)
            let titles = try await table.titles()
            XCTAssertEqual(titles, ["Lightning Bolt"], "Cropping: \(cropEnabled)")
        }
    }

    func testTablePhotoWithoutACardSaysWhy() async throws {
        let table = try makeTable(crops: 0) { _, _ in
            XCTFail("There is no card to recognize")
            return RecognizedCard()
        }
        await table.scan.enqueueCapturedImage(try makePayload(), cropEnabled: true)
        let titles = try await table.titles()
        XCTAssertEqual(titles, ["Unknown"])
        XCTAssertTrue(try XCTUnwrap(table.queue.problem).contains("No card was found"))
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

    func testLocalFailureCanBeDismissed() async throws {
        let table = try makeTable(crops: 1) { _, _ in throw OfflineError.missingAssets }
        await table.scan.enqueueCapturedImage(try makePayload(), cropEnabled: true)
        _ = try await table.titles()
        XCTAssertNotNil(table.queue.problem)
        XCTAssertEqual(table.queue.failedCount, 0, "There is no recognition menu to dismiss it from")
        table.queue.clearFailed()
        XCTAssertNil(table.queue.problem)
        let titles = try await table.titles()
        XCTAssertEqual(titles, ["Unknown"], "The card stays in Results")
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
        crops: Int, boxes: [CGRect] = [],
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
            detectBoxes: { _ in boxes },
            cropImage: { image, hint in
                let found = hint == nil ? crops : 1
                return CardCropResult(crops: Array(repeating: image, count: found), detectedCount: found)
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
