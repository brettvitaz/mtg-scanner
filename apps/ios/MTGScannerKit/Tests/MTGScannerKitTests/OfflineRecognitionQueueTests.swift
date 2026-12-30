#if DEBUG
import SwiftData
import UIKit
import XCTest
@testable import MTGScannerKit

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
        let queue = makeQueue { _ in RecognizedCard(title: "Lightning Bolt") }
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
        let queue = makeQueue { data in
            XCTAssertEqual(data, jpeg.uploadData)
            return RecognizedCard(title: "Lightning Bolt")
        }
        queue.enqueue(payload: jpeg, isCropped: true, apiBaseURL: "", modelContext: container.mainContext,
                      offlineStation: true)
        let item = try await result(queue, container)
        XCTAssertEqual(item.title, "Lightning Bolt")
        XCTAssertEqual(item.resultScanJPEG, jpeg.uploadData)
        XCTAssertTrue(item.isOfflineStationReview)
        XCTAssertNil(item.collection)
        XCTAssertNil(item.deck)
    }

    func testOfflineCorrectionDoesNotCreateUploadEvent() async throws {
        let jpeg = try makePayload()
        let container = try makeContainer()
        let queue = makeQueue { _ in RecognizedCard(title: "Lightning Bolt") }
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
        let queue = makeQueue { _ in throw URLError(.cannotDecodeContentData) }
        queue.enqueue(payload: jpeg, isCropped: true, apiBaseURL: "", modelContext: container.mainContext,
                      offlineStation: true)
        let item = try await result(queue, container)
        XCTAssertEqual(item.title, "Unknown")
        XCTAssertEqual(item.resultScanJPEG, jpeg.uploadData)
    }

    func testCoveredCardIsSkippedWithANoticeInsteadOfSaved() async throws {
        let container = try makeContainer()
        let queue = makeQueue { _ in throw OfflineError.coveredCard }
        let scan = AutoScanViewModel(recognitionQueue: queue)
        queue.enqueue(payload: try makePayload(), isCropped: true, apiBaseURL: "",
                      modelContext: container.mainContext, offlineStation: true)
        for _ in 0..<100 where queue.pendingCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<CollectionItem>()).isEmpty)
        XCTAssertEqual(queue.pendingCount, 0)
        XCTAssertEqual(queue.completedCount, 0)
        XCTAssertEqual(queue.failedCount, 0)
        let notices = scan.identifiedCardsViewModel.recentCards.map(\.notice)
        XCTAssertEqual(notices, ["Straighten the card and scan it again."])
    }

    func testOfflineStationWithoutCropNeverUploadsFullFrame() async throws {
        let jpeg = try makePayload()
        let container = try makeContainer()
        let queue = makeQueue { _ in XCTFail("No crop to recognize"); return RecognizedCard() }
        queue.enqueue(payload: jpeg, apiBaseURL: "", modelContext: container.mainContext, offlineStation: true)
        let item = try await result(queue, container)
        XCTAssertEqual(item.title, "Unknown")
        XCTAssertEqual(item.resultScanJPEG, jpeg.uploadData)
    }

    private func makeQueue(offline: @escaping @Sendable (Data) async throws -> RecognizedCard) -> RecognitionQueue {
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
