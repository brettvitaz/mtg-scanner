#if DEBUG
import SwiftData
import UIKit
import XCTest
@testable import MTGScannerKit

private actor LandingSequence {
    private var count = 0

    func next() -> Int {
        count += 1
        return count
    }
}

@MainActor
final class OfflineRecognitionQueueTests: XCTestCase {
    func testStationRecognizesTheCropOnThePhone() async throws {
        let name = "offline-station-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = AppModel(preferences: defaults)
        let jpeg = try makePayload()
        let container = try makeContainer()
        let queue = makeQueue { _, _ in RecognizedCard(title: "Lightning Bolt") }
        let scan = AutoScanViewModel(
            recognitionQueue: queue,
            detectBox: { _ in CGRect(x: 0.25, y: 0.20, width: 0.3, height: 0.6) },
            cropImage: { image, _ in CardCropResult(crops: [image], detectedCount: 1) }
        )
        scan.appModel = model
        scan.modelContext = container.mainContext
        await scan.processAutoCapturedPayload(jpeg)
        let item = try await result(queue, container)
        XCTAssertEqual(item.title, "Lightning Bolt")
        XCTAssertNotNil(item.resultScanImage)
    }

    func testOfflineSuccessPersistsGuessAndEvidenceWithoutAPI() async throws {
        let jpeg = try makePayload()
        let container = try makeContainer()
        let queue = makeQueue { data, _ in
            XCTAssertEqual(data, jpeg.uploadData)
            return RecognizedCard(title: "Lightning Bolt", confidence: 0.7)
        }
        queue.enqueue(payload: jpeg, isCropped: true, apiBaseURL: "", modelContext: container.mainContext,
                      offlineStation: true)
        let item = try await result(queue, container)
        XCTAssertEqual(item.title, "Lightning Bolt")
        XCTAssertEqual(item.resultScanJPEG, jpeg.uploadData)
        XCTAssertTrue(item.isPrintingUncertain)
        XCTAssertNil(item.collection)
        XCTAssertNil(item.deck)
    }

    func testOfflineCorrectionDoesNotCreateUploadEvent() async throws {
        let jpeg = try makePayload()
        let container = try makeContainer()
        let queue = makeQueue { _, _ in RecognizedCard(title: "Lightning Bolt") }
        queue.enqueue(payload: jpeg, isCropped: true, apiBaseURL: "", modelContext: container.mainContext,
                      offlineStation: true)
        let item = try await result(queue, container)
        let previous = FeedbackIdentification(item)
        item.title = "Chain Lightning"
        try RecognitionFeedbackEvent.capture(
            item: item, previous: previous, context: container.mainContext, baseURL: "http://localhost"
        )
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<RecognitionFeedbackEvent>()).isEmpty)
    }

    func testOfflineFailurePersistsUnknownWithoutAPI() async throws {
        let jpeg = try makePayload()
        let container = try makeContainer()
        let attempts = LandingSequence()
        let queue = makeQueue { _, _ in
            _ = await attempts.next()
            throw URLError(.cannotDecodeContentData)
        }
        queue.enqueue(payload: jpeg, isCropped: true, apiBaseURL: "", modelContext: container.mainContext,
                      offlineStation: true)
        let item = try await result(queue, container)
        XCTAssertEqual(item.title, "Unknown")
        XCTAssertEqual(item.uncertainty, "Card uncertain")
        XCTAssertEqual(item.resultScanJPEG, jpeg.uploadData)
        let next = await attempts.next()
        XCTAssertEqual(next, 3, "It was tried twice")
    }

    func testABriefErrorIsTriedAgainWithTheSamePicture() async throws {
        let jpeg = try makePayload()
        let container = try makeContainer()
        let attempts = LandingSequence()
        let queue = makeQueue { data, automatic in
            XCTAssertEqual(data, jpeg.uploadData)
            XCTAssertTrue(automatic)
            guard await attempts.next() > 1 else { throw URLError(.unknown) }
            return RecognizedCard(title: "Lightning Bolt", confidence: 0.99)
        }
        queue.enqueue(payload: jpeg, isCropped: true, apiBaseURL: "", modelContext: container.mainContext,
                      offlineStation: true, automatic: true)
        let item = try await result(queue, container)
        XCTAssertEqual(item.title, "Lightning Bolt")
        XCTAssertNil(item.uncertainty)
        XCTAssertNil(queue.problem)
    }

    func testAFaultInTheAppsOwnDataIsNotTriedAgain() async throws {
        for fault in [OfflineError.missingAssets, .invalidAssets] {
            let container = try makeContainer()
            let attempts = LandingSequence()
            let queue = makeQueue { _, _ in
                _ = await attempts.next()
                throw fault
            }
            queue.enqueue(payload: try makePayload(), isCropped: true, apiBaseURL: "",
                          modelContext: container.mainContext, offlineStation: true)
            _ = try await result(queue, container)
            let next = await attempts.next()
            XCTAssertEqual(next, 2, "It was tried once")
        }
    }

    func testBadLandingIsDroppedSilentlyAndTheNextPictureIsSaved() async throws {
        let container = try makeContainer()
        let payload = try makePayload()
        let landings = LandingSequence()
        let queue = makeQueue { _, _ in
            guard await landings.next() > 1 else { throw OfflineError.coveredCard }
            return RecognizedCard(title: "Lightning Bolt")
        }
        let scan = AutoScanViewModel(recognitionQueue: queue)
        let model = AppModel(preferences: try XCTUnwrap(UserDefaults(suiteName: "bad-landing-\(UUID())")))
        scan.appModel = model
        let enqueue = {
            queue.enqueue(payload: payload, isCropped: true, apiBaseURL: "",
                          modelContext: container.mainContext, offlineStation: true)
        }
        enqueue()
        for _ in 0..<100 where queue.pendingCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<CollectionItem>()).isEmpty)
        XCTAssertEqual(queue.completedCount, 0)
        XCTAssertTrue(scan.identifiedCardsViewModel.recentCards.isEmpty)
        enqueue()
        let item = try await result(queue, container)
        XCTAssertEqual(item.title, "Lightning Bolt")
    }

    func testOnlyAutomaticCapturesAreMarkedAutomatic() async throws {
        let container = try makeContainer()
        let payload = try makePayload()
        let queue = makeQueue { _, automatic in RecognizedCard(title: automatic ? "automatic" : "manual") }
        let scan = AutoScanViewModel(
            recognitionQueue: queue, capturePhoto: { payload },
            detectBox: { _ in CGRect(x: 0.25, y: 0.2, width: 0.3, height: 0.6) },
            cropImage: { image, _ in CardCropResult(crops: [image], detectedCount: 1) }
        )
        let model = AppModel(preferences: try XCTUnwrap(UserDefaults(suiteName: "automatic-\(UUID())")))
        scan.appModel = model
        scan.modelContext = container.mainContext
        scan.captureDelay = 0
        scan.start()
        scan.captureManually()
        try await waitForResults(1, queue)
        scan.presenceTracker.onNewCardSignal?(CGRect(x: 0.25, y: 0.2, width: 0.3, height: 0.6), scan.scanSessionID)
        try await waitForResults(2, queue)
        scan.stop()
        let titles = try container.mainContext.fetch(FetchDescriptor<CollectionItem>()).map(\.title)
        XCTAssertEqual(Set(titles), ["manual", "automatic"])
    }

    private func waitForResults(_ count: Int, _ queue: RecognitionQueue) async throws {
        for _ in 0..<300 where queue.completedCount < count { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(queue.completedCount, count)
    }

    func testOfflineStationWithoutCropNeverUploadsFullFrame() async throws {
        let jpeg = try makePayload()
        let container = try makeContainer()
        let queue = makeQueue { _, _ in XCTFail("No crop to recognize"); return RecognizedCard() }
        queue.enqueue(payload: jpeg, apiBaseURL: "", modelContext: container.mainContext, offlineStation: true)
        let item = try await result(queue, container)
        XCTAssertEqual(item.title, "Unknown")
        XCTAssertEqual(item.resultScanJPEG, jpeg.uploadData)
    }

    func testABetterPictureReplacesTheSavedCard() async throws {
        let result = try await scanTwice(replacing: true)
        XCTAssertEqual(result.items.map(\.collectorNumber), ["2"])
        XCTAssertEqual(result.saved, 1)
        XCTAssertEqual(result.announced, 1, "The card was already announced")
    }

    func testAnotherCopyIsSavedBesideTheFirst() async throws {
        let result = try await scanTwice(replacing: false)
        XCTAssertEqual(result.items.count, 2)
        XCTAssertEqual(result.saved, 2)
        XCTAssertEqual(result.announced, 2)
    }

    func testAnEditedCardIsNeverReplaced() async throws {
        let items = try await scanTwice(replacing: true) { item, _ in item.foil = true }.items
        XCTAssertEqual(items.count, 2)
    }

    func testAConfirmedPrintingIsNeverReplaced() async throws {
        let items = try await scanTwice(replacing: true, sure: (false, true)) { item, _ in
            item.isPrintingUncertain = false
        }.items
        XCTAssertEqual(items.count, 2)
    }

    func testAVerifiedCardIsNeverReplaced() async throws {
        let items = try await scanTwice(replacing: true) { item, _ in item.review = .rejected }.items
        XCTAssertEqual(items.count, 2)
    }

    func testAFiledCardIsNeverReplaced() async throws {
        let items = try await scanTwice(replacing: true) { item, context in
            let collection = CardCollection(name: "Binder")
            context.insert(collection)
            item.collection = collection
        }.items
        XCTAssertEqual(items.count, 2)
    }

    func testADeletedCardIsSavedAgain() async throws {
        let items = try await scanTwice(replacing: true) { item, context in
            context.delete(item)
            try context.save()
        }.items
        XCTAssertEqual(items.map(\.collectorNumber), ["2"])
    }

    func testAPictureTakenMuchLaterReplacesNothing() async throws {
        let items = try await scanTwice(replacing: true, gap: 11).items
        XCTAssertEqual(items.count, 2)
    }

    func testACopyScannedAfterAZoomChangeReplacesNothing() async throws {
        let result = try await scanTwice(replacing: true, sameSession: false)
        XCTAssertEqual(result.items.count, 2, "A new session can frame cards at another size")
        XCTAssertEqual(result.announced, 2)
    }

    func testASurePrintingSurvivesAnUnsureReplacement() async throws {
        let items = try await scanTwice(replacing: true, sure: (true, false)).items
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(item.collectorNumber, "1")
        XCTAssertFalse(item.isPrintingUncertain)
        XCTAssertEqual(item.resultScanJPEG, try makePayload(width: 25).uploadData, "The better picture is kept")
    }

    private struct TwoScans {
        let items: [CollectionItem]
        let saved: Int
        let announced: Int
    }

    private func scanTwice(
        replacing: Bool, sure: (Bool, Bool) = (true, true), gap: TimeInterval = 3, sameSession: Bool = true,
        between: (CollectionItem, ModelContext) throws -> Void = { _, _ in }
    ) async throws -> TwoScans {
        let container = try makeContainer(), context = container.mainContext
        let landings = LandingSequence(), first = UUID()
        let queue = RecognitionQueue(recognizeOffline: { _, _ in
            let number = await landings.next()
            let isSure = number == 1 ? sure.0 : sure.1
            return OfflineScan(
                card: RecognizedCard(
                    title: "Storm Crow", collectorNumber: "\(number)",
                    confidence: isSure ? 0.99 : RecognizedCard.uncertainConfidence),
                id: number == 1 ? first : UUID(), replaces: number == 2 && replacing ? first : nil)
        })
        var announced = 0
        queue.onCardIdentified = { _ in announced += 1 }
        let start = Date.now, sessions = [UUID(), UUID()]
        for scan in 0..<2 {
            queue.enqueue(
                payload: try makePayload(width: 24 + CGFloat(scan)), isCropped: true, apiBaseURL: "",
                modelContext: context, offlineStation: true, automatic: true,
                sessionID: sessions[sameSession ? 0 : scan], capturedAt: start.addingTimeInterval(Double(scan) * gap))
            for _ in 0..<300 where queue.pendingCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
            if scan == 0 {
                try between(try XCTUnwrap(try context.fetch(FetchDescriptor<CollectionItem>()).first), context)
            }
        }
        let items = try context.fetch(FetchDescriptor<CollectionItem>())
        containers.append(container)
        return TwoScans(items: items, saved: queue.completedCount, announced: announced)
    }

    /// Keeps each store alive while a test reads its items.
    private var containers = [ModelContainer]()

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

    private func result(_ queue: RecognitionQueue, _ container: ModelContainer) async throws -> CollectionItem {
        for _ in 0..<100 where queue.pendingCount > 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        let items = try container.mainContext.fetch(FetchDescriptor<CollectionItem>())
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(queue.completedCount, 1)
        XCTAssertEqual(queue.failedCount, 0)
        return try XCTUnwrap(items.first)
    }
}
#endif
