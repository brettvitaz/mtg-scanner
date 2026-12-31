#if DEBUG
import SwiftData
import UIKit
import XCTest
@testable import MTGScannerKit

@MainActor
final class OfflineReplacementSessionTests: XCTestCase {
    private var containers = [ModelContainer]()

    func testABetterPictureReplacesTheCardWhileTheZoomStays() async throws {
        let count = try await savedCards { _ in }
        XCTAssertEqual(count, 1)
    }

    func testACopyScannedAfterAZoomChangeIsKept() async throws {
        let count = try await savedCards { XCTAssertTrue($0.prepareForZoomChange(from: 1.5, to: 1)) }
        XCTAssertEqual(count, 2)
    }

    /// Scans twice, where the recognizer takes the second picture for a better one of the first card.
    private func savedCards(between: (AutoScanViewModel) -> Void) async throws -> Int {
        let name = "offline-session-tests-\(UUID())"
        let model = AppModel(preferences: try XCTUnwrap(UserDefaults(suiteName: name)))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        model.debugOfflineStationRecognition = true
        let container = try ModelContainer(
            for: CollectionItem.self, CardCollection.self, Deck.self, RecognitionFeedbackEvent.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        containers.append(container)
        let first = UUID()
        let queue = RecognitionQueue(recognizeOffline: { _, _ in
            OfflineScan(card: RecognizedCard(title: "Storm Crow", confidence: 0.99), id: first, replaces: first)
        })
        let scan = AutoScanViewModel(
            recognitionQueue: queue, detectBox: { _ in CGRect(x: 0.25, y: 0.2, width: 0.3, height: 0.6) },
            cropImage: { image, _ in CardCropResult(crops: [image], detectedCount: 1) })
        scan.appModel = model
        scan.modelContext = container.mainContext
        scan.start()
        defer { scan.stop() }
        for number in 0..<2 {
            if number == 1 { between(scan) }
            await scan.processAutoCapturedPayload(try makePayload())
            for _ in 0..<300 where queue.pendingCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
        }
        return try container.mainContext.fetch(FetchDescriptor<CollectionItem>()).count
    }

    private func makePayload() throws -> RecognitionImagePayload {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 32)).image { context in
            UIColor.gray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 24, height: 32))
        }
        return try XCTUnwrap(RecognitionImagePayload.generatedJPEG(from: image))
    }
}
#endif
