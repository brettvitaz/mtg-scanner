import SwiftData
import XCTest
@testable import MTGScannerKit

@MainActor
final class RecognitionQueueTests: XCTestCase {

    // MARK: - Counts

    func testInitialCountsAreZero() {
        let queue = makeFailingQueue()
        XCTAssertEqual(queue.pendingCount, 0)
        XCTAssertEqual(queue.completedCount, 0)
        XCTAssertEqual(queue.failedCount, 0)
    }

    func testEnqueueIncrementsPendingCount() {
        let queue = makeFailingQueue()
        for count in 1...3 {
            queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil)
            XCTAssertEqual(queue.pendingCount, count)
        }
    }

    func testSuccessfulJobIncrementsCompletedCount() async throws {
        let queue = makeQueue()
        queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil)
        try await waitUntilIdle(queue)
        XCTAssertEqual(queue.completedCount, 1)
        XCTAssertEqual(queue.failedCount, 0)
        XCTAssertNil(queue.problem)
    }

    // MARK: - Problems

    func testACardThatCannotBePreparedCountsAsFailed() async throws {
        let queue = makeQueue()
        let scan = AutoScanViewModel(
            recognitionQueue: queue,
            cropImage: { image, _ in CardCropResult(crops: [UIImage(), image], detectedCount: 2) })
        await scan.enqueueCapturedImage(makeImage())
        try await waitUntilIdle(queue)
        XCTAssertEqual(queue.completedCount, 1, "The other card is still recognized")
        XCTAssertEqual(queue.failedCount, 1)
        XCTAssertNotNil(queue.problem)
        XCTAssertTrue(queue.showsProblem, "The other card in the photo doesn't hide the message")
    }

    func testACardThatCannotBeRecognizedIsSavedOnceAndSaysWhy() async throws {
        let attempts = Counter()
        let queue = RecognitionQueue(recognize: { _, _ in
            await attempts.increment()
            throw OfflineError.noCandidates
        })
        let context = try makeScanCountContext()
        queue.enqueue(image: makeImage(), isCropped: true, modelContext: context)
        try await waitUntilIdle(queue)
        let reason = try XCTUnwrap(OfflineError.noCandidates.errorDescription)
        XCTAssertTrue(try XCTUnwrap(queue.problem).contains(reason))
        XCTAssertEqual(try context.fetch(FetchDescriptor<CollectionItem>()).map(\.title), ["Unknown"])
        XCTAssertEqual(queue.completedCount, 1)
        XCTAssertEqual(queue.failedCount, 0, "It is in Results, so nothing is left to dismiss")
        let count = await attempts.total
        XCTAssertEqual(count, 2, "It is tried once more, in case the error was a brief one")
    }

    func testAPhotoWithoutACardIsNotRecognizedAndSaysWhy() async throws {
        let queue = RecognitionQueue(recognize: { _, _ in
            XCTFail("There is no card to recognize")
            return OfflineScan(card: RecognizedCard())
        })
        queue.enqueue(image: makeImage(), modelContext: nil)
        try await waitUntilIdle(queue)
        XCTAssertEqual(queue.problem, "No card found")
        XCTAssertEqual(queue.completedCount, 1)
    }

    func testAProblemLeavesTheScreenByItself() async throws {
        let queue = makeFailingQueue()
        queue.problemDuration = .milliseconds(300)
        var wasShown = false
        queue.onProblem = { [unowned queue] _ in wasShown = queue.showsProblem }
        queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil)
        for _ in 0..<500 where !wasShown || queue.showsProblem { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(wasShown)
        XCTAssertFalse(queue.showsProblem)
        XCTAssertNil(queue.problem)
    }

    func testAnUnpreparedCardStaysInTheMenuUntilItIsDismissed() async throws {
        let queue = makeQueue()
        queue.problemDuration = .milliseconds(100)
        queue.enqueue(image: UIImage(), isCropped: true, modelContext: nil)
        XCTAssertTrue(queue.showsProblem)
        for _ in 0..<500 where queue.showsProblem { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(queue.showsProblem)
        XCTAssertNotNil(queue.problem, "The recognition menu still says why")
        queue.clearFailed()
        XCTAssertEqual(queue.failedCount, 0)
        XCTAssertNil(queue.problem)
    }

    func testALaterSuccessHidesTheNoteButKeepsAnUnpreparedCard() async throws {
        let queue = makeQueue()
        queue.problemDuration = .seconds(60)
        queue.enqueue(image: UIImage(), isCropped: true, modelContext: nil)
        XCTAssertTrue(queue.showsProblem)
        queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil)
        try await waitUntilIdle(queue)
        XCTAssertFalse(queue.showsProblem)
        XCTAssertEqual(queue.failedCount, 1)
        XCTAssertNotNil(queue.problem, "The recognition menu still says why")
    }

    func testEachProblemIsSpokenInTheQueue() async throws {
        let queue = makeFailingQueue()
        let scan = AutoScanViewModel(detectorProvider: { nil }, recognitionQueue: queue)
        var spoken = [String]()
        scan.feedback.announce = { message, queued in
            XCTAssertTrue(queued, "It must not interrupt the capture announcement")
            spoken.append(message)
        }
        for _ in 0..<2 { queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil) }
        for _ in 0..<500 where spoken.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        let reason = try XCTUnwrap(queue.problem)
        XCTAssertEqual(spoken, [reason, reason])
    }

    func testASecondProblemIsShownForItsFullTime() async throws {
        let queue = makeFailingQueue()
        queue.problemDuration = .milliseconds(500)
        queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil)
        for _ in 0..<200 where queue.completedCount == 0 { try await Task.sleep(for: .milliseconds(5)) }
        queue.problemDuration = .seconds(60)
        queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil)
        for _ in 0..<200 where queue.completedCount == 1 { try await Task.sleep(for: .milliseconds(5)) }
        // Longer than the first message lasts.
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(queue.showsProblem, "The first message's timer must not hide the second one")
    }

    // MARK: - Concurrency

    func testMaxConcurrentDefaultIsTwo() {
        XCTAssertEqual(makeFailingQueue().maxConcurrent, 2)
    }

    func testConcurrencyLimitIsRespected() async throws {
        let counter = Counter()
        let queue = RecognitionQueue(recognize: { _, _ in
            await counter.increment()
            try await Task.sleep(for: .milliseconds(50))
            await counter.decrement()
            return island()
        })
        queue.maxConcurrent = 2
        for _ in 0..<6 { queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil) }
        try await waitUntilIdle(queue)
        XCTAssertEqual(queue.completedCount, 6)
        let peak = await counter.peak
        XCTAssertLessThanOrEqual(peak, 2)
    }
}

// MARK: - Cancel

@MainActor
final class RecognitionQueueCancelTests: XCTestCase {

    func testCancelAllClearsPendingCount() {
        let queue = RecognitionQueue(recognize: { _, _ in
            try await Task.sleep(for: .seconds(10))
            return island()
        })
        queue.maxConcurrent = 1
        for _ in 0..<4 { queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil) }
        queue.cancelAll()
        XCTAssertEqual(queue.pendingCount, 0)
    }

    func testCancelAllAllowsNewJobsAfterCancel() async throws {
        let counter = Counter()
        let queue = RecognitionQueue(recognize: { _, _ in
            await counter.increment()
            if await counter.total == 1 { try await Task.sleep(for: .seconds(10)) }
            return island()
        })
        queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil)
        for _ in 0..<200 {
            if await counter.total > 0 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        queue.cancelAll()
        queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil)
        try await waitUntilIdle(queue)
        XCTAssertEqual(queue.completedCount, 1)
    }

    func testCancelAllPreservesFinishedCounts() async throws {
        let queue = makeQueue()
        queue.enqueue(image: UIImage(), isCropped: true, modelContext: nil)
        queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil)
        try await waitUntilIdle(queue)
        queue.enqueue(image: makeImage(), isCropped: true, modelContext: nil)
        queue.cancelAll()
        XCTAssertEqual(queue.completedCount, 1)
        XCTAssertEqual(queue.failedCount, 1)
        XCTAssertEqual(queue.pendingCount, 0)
    }
}

// MARK: - Helpers

private actor Counter {
    private(set) var total = 0
    private(set) var peak = 0
    private var current = 0

    func increment() { total += 1; current += 1; peak = max(peak, current) }
    func decrement() { current -= 1 }
}

private func island() -> OfflineScan {
    OfflineScan(card: RecognizedCard(title: "Island", edition: "Test"))
}

@MainActor
private func makeQueue() -> RecognitionQueue {
    RecognitionQueue(recognize: { _, _ in island() })
}

@MainActor
private func makeFailingQueue() -> RecognitionQueue {
    RecognitionQueue(recognize: { _, _ in throw OfflineError.noCandidates })
}

@MainActor
private func waitUntilIdle(_ queue: RecognitionQueue) async throws {
    for _ in 0..<500 where queue.pendingCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertEqual(queue.pendingCount, 0, "Recognition did not settle")
}

private func makeImage() -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { context in
        UIColor.red.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
    }
}
