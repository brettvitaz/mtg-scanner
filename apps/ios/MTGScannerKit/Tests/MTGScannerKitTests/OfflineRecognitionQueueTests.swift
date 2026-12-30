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
    func testPreferenceStartsOffAndPersistsOptIn() throws {
        let name = "offline-recognition-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let model = AppModel(preferences: defaults)
        XCTAssertFalse(model.debugOfflineStationRecognition)
        model.debugOfflineStationRecognition = true
        XCTAssertTrue(AppModel(preferences: defaults).debugOfflineStationRecognition)
    }

    func testStationPipelineUsesOptInAfterExistingCrop() async throws {
        let name = "offline-station-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = AppModel(preferences: defaults)
        model.debugOfflineStationRecognition = true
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
        let queue = makeQueue { _, _ in throw URLError(.cannotDecodeContentData) }
        queue.enqueue(payload: jpeg, isCropped: true, apiBaseURL: "", modelContext: container.mainContext,
                      offlineStation: true)
        let item = try await result(queue, container)
        XCTAssertEqual(item.title, "Unknown")
        XCTAssertEqual(item.resultScanJPEG, jpeg.uploadData)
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
        model.debugOfflineStationRecognition = true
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

    private func makeQueue(
        offline: @escaping @Sendable (Data, Bool) async throws -> RecognizedCard
    ) -> RecognitionQueue {
        RecognitionQueue(
            recognize: { _, _, _, _ in XCTFail("Unexpected remote single request"); return .sample },
            recognizeBatch: { _, _, _ in XCTFail("Unexpected remote batch request"); return .sample },
            recognizeOffline: offline
        )
    }

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: CollectionItem.self, RecognitionFeedbackEvent.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func makePayload() throws -> RecognitionImagePayload {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 32)).image { _ in }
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
