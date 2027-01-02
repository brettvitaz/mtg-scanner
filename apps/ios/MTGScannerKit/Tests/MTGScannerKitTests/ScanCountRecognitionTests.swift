import SwiftData
import UIKit
import XCTest
@testable import MTGScannerKit

@MainActor
final class ScanCountRecognitionTests: XCTestCase {
    func testManualAndAutoRunsCountEachInsertedCardAndPreserveToasts() async throws {
        let app = AppModel()
        let context = try makeScanCountContext()
        let queue = successfulQueue()
        let vm = makeViewModel(app: app, queue: queue, context: context)
        await vm.enqueueCapturedImage(makeScanCountPhoto())
        await waitForQueue(queue)
        XCTAssertEqual(app.newlyScannedCardCount, 2)
        vm.start()
        await vm.processAutoCapturedPayload(makeScanCountPhoto())
        await waitForQueue(queue)
        vm.stop()
        vm.start()
        await vm.enqueueCapturedImage(makeScanCountPhoto())
        await waitForQueue(queue)
        XCTAssertEqual(app.newlyScannedCardCount, 5)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CollectionItem>()), 5)
        XCTAssertEqual(vm.identifiedCardsViewModel.recentCards.map(\.title), ["Island", "Island"])
        vm.stop()
    }

    func testServerRetryCountsSuccessOnce() async throws {
        let attempts = ScanCountAttempts()
        let app = AppModel()
        let context = try makeScanCountContext()
        let queue = RecognitionQueue(recognize: { _, _, _, _ in
            if await attempts.next() == 1 { throw URLError(.notConnectedToInternet) }
            return Self.cards()
        })
        let vm = makeViewModel(app: app, queue: queue, context: context)
        queue.enqueue(payload: makeScanCountPhoto(), apiBaseURL: "", modelContext: context)
        await waitForQueue(queue)
        XCTAssertEqual(app.newlyScannedCardCount, 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CollectionItem>()), 2)
        withExtendedLifetime(vm) {}
    }

    func testFailedAndEmptyServerResponsesAddNothing() async throws {
        let app = AppModel()
        let context = try makeScanCountContext()
        let queues = [
            RecognitionQueue(recognize: { _, _, _, _ in throw URLError(.notConnectedToInternet) }),
            RecognitionQueue(recognize: { _, _, _, _ in RecognitionResult(cards: []) })
        ]
        for queue in queues {
            let vm = makeViewModel(app: app, queue: queue, context: context)
            queue.enqueue(payload: makeScanCountPhoto(), apiBaseURL: "", modelContext: context)
            await waitForQueue(queue)
            XCTAssertEqual(app.newlyScannedCardCount, 0)
            withExtendedLifetime(vm) {}
        }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CollectionItem>()), 0)
    }

    func testCardsThatCannotBeSavedAreNotCounted() async throws {
        let app = AppModel()
        let queue = successfulQueue()
        let vm = makeViewModel(app: app, queue: queue, context: nil)
        await vm.enqueueCapturedImage(makeScanCountPhoto())
        await waitForQueue(queue)
        XCTAssertEqual(app.newlyScannedCardCount, 0)
    }

    func testPendingAndCancelledRecognitionsAddNothing() async throws {
        let gate = ScanCountRecognitionGate()
        let app = AppModel()
        let context = try makeScanCountContext()
        let attempts = ScanCountAttempts()
        let queue = RecognitionQueue(recognizeOffline: { _, _ in
            if await attempts.next() == 1 { return await gate.result() }
            return Self.island()
        })
        queue.maxConcurrent = 1
        defer { queue.cancelAll(); Task { await gate.finish(Self.island()) } }
        let vm = makeViewModel(app: app, queue: queue, context: context, cards: 1)
        await vm.enqueueCapturedImage(makeScanCountPhoto())
        try await gate.waitUntilStarted()
        XCTAssertEqual(app.newlyScannedCardCount, 0)
        queue.cancelAll()
        await gate.finish(Self.island())
        for _ in 0..<20 { await Task.yield() }
        // With one worker, this job can finish only after the cancelled worker has exited.
        await vm.enqueueCapturedImage(makeScanCountPhoto())
        await waitForQueue(queue)
        XCTAssertEqual(queue.completedCount, 1)
        XCTAssertEqual(app.newlyScannedCardCount, 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CollectionItem>()), 1)
        XCTAssertEqual(vm.identifiedCardsViewModel.recentCards.map(\.title), ["Island"])
    }

    func testLateCompletionWhileResultsIsSelectedIsSeen() async throws {
        try await assertLateCompletion(resultsStillSelected: true, expectedCount: 0)
    }

    func testLateCompletionAfterLeavingResultsStartsNewCount() async throws {
        try await assertLateCompletion(resultsStillSelected: false, expectedCount: 1)
    }

    private func assertLateCompletion(resultsStillSelected: Bool, expectedCount: Int) async throws {
        let gate = ScanCountRecognitionGate()
        let app = AppModel()
        let context = try makeScanCountContext()
        let queue = RecognitionQueue(recognizeOffline: { _, _ in await gate.result() })
        defer { queue.cancelAll(); Task { await gate.finish(Self.island()) } }
        let vm = makeViewModel(app: app, queue: queue, context: context, cards: 1)
        await vm.enqueueCapturedImage(makeScanCountPhoto())
        try await gate.waitUntilStarted()
        app.recordScannedCard()
        app.selectTab(.results)
        vm.stop()
        if !resultsStillSelected { app.selectTab(.settings) }
        await gate.finish(Self.island())
        await waitForQueue(queue)
        XCTAssertEqual(app.newlyScannedCardCount, expectedCount)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CollectionItem>()), 1)
    }

    private func successfulQueue() -> RecognitionQueue {
        RecognitionQueue(recognizeOffline: { _, _ in Self.island() })
    }

    nonisolated private static func island() -> OfflineScan {
        OfflineScan(card: RecognizedCard(title: "Island", edition: "Test"))
    }

    nonisolated private static func cards() -> RecognitionResult {
        RecognitionResult(cards: [
            RecognizedCard(title: "Island", edition: "Test"),
            RecognizedCard(title: "Island", edition: "Test")
        ])
    }

    /// `cards` is how many cards a Table photo splits into. Station always takes one.
    private func makeViewModel(
        app: AppModel, queue: RecognitionQueue, context: ModelContext?, cards: Int = 2
    ) -> AutoScanViewModel {
        let vm = AutoScanViewModel(
            detectorProvider: { nil }, recognitionQueue: queue,
            detectBox: { _ in CGRect(x: 0.25, y: 0.2, width: 0.3, height: 0.6) },
            cropImage: { image, _ in
                CardCropResult(crops: Array(repeating: image, count: cards), detectedCount: cards)
            })
        vm.appModel = app
        vm.modelContext = context
        return vm
    }

    private func waitForQueue(_ queue: RecognitionQueue) async {
        for _ in 0..<200 where queue.pendingCount > 0 {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(queue.pendingCount, 0, "Recognition did not settle")
    }
}

private actor ScanCountAttempts {
    private var count = 0
    func next() -> Int { count += 1; return count }
}

private actor ScanCountRecognitionGate {
    private var continuation: CheckedContinuation<OfflineScan, Never>?

    func result() async -> OfflineScan {
        await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilStarted() async throws {
        for _ in 0..<200 {
            if continuation != nil { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw URLError(.timedOut)
    }

    func finish(_ result: OfflineScan) {
        continuation?.resume(returning: result)
        continuation = nil
    }
}
