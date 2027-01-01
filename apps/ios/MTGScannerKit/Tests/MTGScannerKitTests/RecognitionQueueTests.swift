import XCTest
@testable import MTGScannerKit

@MainActor
final class RecognitionQueueTests: XCTestCase {

    // MARK: - Initial State

    func testInitialCountsAreZero() {
        let queue = makeFailingQueue()
        XCTAssertEqual(queue.pendingCount, 0)
        XCTAssertEqual(queue.completedCount, 0)
        XCTAssertEqual(queue.failedCount, 0)
    }

    // MARK: - Enqueue

    func testACardThatCannotBePreparedCountsAsFailed() async throws {
        let queue = RecognitionQueue(
            recognize: { _, _, _, _ in XCTFail("The photo has cards to send"); return .sample },
            recognizeBatch: { _, _, _ in .sample })
        let scan = AutoScanViewModel(
            recognitionQueue: queue,
            cropImage: { image, _ in CardCropResult(crops: [UIImage(), image], detectedCount: 2) })
        await scan.enqueueCapturedImage(makeImage(), cropEnabled: true)
        for _ in 0..<500 where queue.pendingCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(queue.completedCount, 1, "The other card is still recognized")
        XCTAssertEqual(queue.failedCount, 1)
        XCTAssertNotNil(queue.problem)
        XCTAssertTrue(queue.showsProblem, "The other card in the photo doesn't hide the message")
    }

    func testEnqueueIncrementsPendingCount() {
        let queue = makeFailingQueue()
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        XCTAssertEqual(queue.pendingCount, 1)
    }

    func testEnqueueMultipleIncrementsCorrectly() {
        let queue = makeFailingQueue()
        for _ in 0..<3 {
            queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        }
        XCTAssertEqual(queue.pendingCount, 3)
    }

    // MARK: - Failure Handling

    func testFailedJobsIncrementFailedCount() async throws {
        let queue = makeFailingQueue()
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(queue.pendingCount, 0)
        XCTAssertEqual(queue.failedCount, 1)
        XCTAssertEqual(queue.completedCount, 0)
    }

    func testRetryOnce() async throws {
        nonisolated(unsafe) var callCount = 0
        let queue = RecognitionQueue(recognize: { _, _, _, _ in
            callCount += 1
            throw URLError(.networkConnectionLost)
        })
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(200))
        // Should have been called twice: original + 1 retry
        XCTAssertEqual(callCount, 2)
        XCTAssertEqual(queue.failedCount, 1)
    }

    func testAFailureSaysWhyUntilItIsRetriedOrDismissed() async throws {
        let notFound = NSError(
            domain: APIClient.errorDomain, code: 404, userInfo: [NSLocalizedDescriptionKey: "<html>Not Found</html>"])
        let causes: [(Error, String)] = [
            (URLError(.cannotConnectToHost), "Couldn’t reach the recognition server"),
            (notFound, "error 404"),
            (APIClient.APIError.invalidResponse, "couldn’t read"),
            (APIClient.APIError.invalidBaseURL, "address")
        ]
        for (error, expected) in causes {
            let queue = RecognitionQueue(recognize: { _, _, _, _ in throw error })
            queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
            for _ in 0..<200 where queue.failedCount == 0 { try await Task.sleep(for: .milliseconds(10)) }
            let problem = try XCTUnwrap(queue.problem)
            XCTAssertTrue(problem.contains(expected), problem)
            XCTAssertFalse(problem.contains("<html>"), "A web page is not a reason")
            queue.clearFailed()
            XCTAssertNil(queue.problem)
        }
    }

    // MARK: - Success

    func testSuccessfulJobIncrementsCompletedCount() async throws {
        let queue = RecognitionQueue(recognize: { _, _, _, _ in RecognitionResult.sample })
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(queue.completedCount, 1)
        XCTAssertEqual(queue.pendingCount, 0)
        XCTAssertEqual(queue.failedCount, 0)
    }

    func testAnAnswerWithoutCardsIsAFailureThatSaysWhy() async throws {
        for isCropped in [false, true] {
            nonisolated(unsafe) var requests = 0
            let empty: @Sendable () -> RecognitionResult = { requests += 1; return RecognitionResult(cards: []) }
            let queue = RecognitionQueue(recognize: { _, _, _, _ in empty() }, recognizeBatch: { _, _, _ in empty() })
            queue.enqueue(image: makeImage(), isCropped: isCropped, apiBaseURL: "http://localhost", modelContext: nil)
            for _ in 0..<200 where queue.pendingCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(queue.problem, "No card found")
            XCTAssertEqual(queue.failedCount, 1, "The scan can be retried or dismissed")
            XCTAssertEqual(queue.completedCount, 0)
            XCTAssertEqual(requests, 1, "The server did answer, so it isn't asked again by itself")
        }
    }

    func testAFailureLeavesTheScreenButStaysInTheMenu() async throws {
        let queue = makeFailingQueue()
        queue.problemDuration = .milliseconds(300)
        var wasShown = false
        queue.onProblem = { [unowned queue] _ in wasShown = queue.showsProblem }
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        for _ in 0..<500 where !wasShown || queue.showsProblem { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(wasShown)
        XCTAssertFalse(queue.showsProblem)
        XCTAssertNotNil(queue.problem, "The recognition menu still says why")
        XCTAssertEqual(queue.failedCount, 1)
    }

    func testALaterSuccessHidesTheNoteWhileAFailedScanWaits() async throws {
        nonisolated(unsafe) var works = false
        let queue = RecognitionQueue(recognize: { _, _, _, _ in
            guard works else { throw URLError(.notConnectedToInternet) }
            return RecognitionResult.sample
        })
        queue.problemDuration = .seconds(60)
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        for _ in 0..<500 where queue.failedCount == 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(queue.showsProblem)
        works = true
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        for _ in 0..<500 where queue.completedCount == 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(queue.showsProblem)
        XCTAssertEqual(queue.failedCount, 1)
        XCTAssertNotNil(queue.problem, "The recognition menu still says why")
    }

    func testEachFailureIsSpokenInTheQueue() async throws {
        let queue = makeFailingQueue()
        let scan = AutoScanViewModel(detectorProvider: { nil }, recognitionQueue: queue)
        var spoken = [String]()
        scan.feedback.announce = { message, queued in
            XCTAssertTrue(queued, "It must not interrupt the capture announcement")
            spoken.append(message)
        }
        for _ in 0..<2 {
            queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        }
        for _ in 0..<500 where spoken.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        let reason = try XCTUnwrap(queue.problem)
        XCTAssertEqual(spoken, [reason, reason])
    }

    func testASecondFailureIsShownForItsFullTime() async throws {
        let queue = makeFailingQueue()
        queue.problemDuration = .milliseconds(500)
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        for _ in 0..<200 where queue.failedCount == 0 { try await Task.sleep(for: .milliseconds(5)) }
        queue.problemDuration = .seconds(60)
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        for _ in 0..<200 where queue.failedCount == 1 { try await Task.sleep(for: .milliseconds(5)) }
        // Longer than the first message lasts.
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(queue.showsProblem, "The first message's timer must not hide the second one")
    }

    // MARK: - Cropped vs Uncropped Routing

    func testUncroppedJobCallsSingleEndpoint() async throws {
        nonisolated(unsafe) var singleCalled = false
        let queue = RecognitionQueue(
            recognize: { _, _, _, _ in singleCalled = true; return RecognitionResult(cards: []) },
            recognizeBatch: { _, _, _ in XCTFail("batch should not be called"); return RecognitionResult(cards: []) }
        )
        queue.enqueue(image: makeImage(), isCropped: false, apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(singleCalled)
    }

    func testUncroppedPayloadPreservesOriginalBytesAndContentType() async throws {
        let originalBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x01, 0x02])
        nonisolated(unsafe) var receivedData: Data?
        nonisolated(unsafe) var receivedFilename: String?
        nonisolated(unsafe) var receivedContentType: String?

        let queue = RecognitionQueue(
            recognize: { data, filename, contentType, _ in
                receivedData = data
                receivedFilename = filename
                receivedContentType = contentType
                return RecognitionResult(cards: [])
            },
            recognizeBatch: { _, _, _ in
                XCTFail("batch should not be called")
                return RecognitionResult(cards: [])
            }
        )

        queue.enqueue(
            payload: makePayload(
                uploadData: originalBytes,
                contentType: "image/png",
                preferredFilenameExtension: "png"
            ),
            isCropped: false,
            apiBaseURL: "http://localhost",
            modelContext: nil
        )

        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(receivedData, originalBytes)
        XCTAssertEqual(receivedContentType, "image/png")
        XCTAssertEqual(receivedFilename?.suffix(4), ".png")
    }

    func testCroppedJobCallsBatchEndpoint() async throws {
        nonisolated(unsafe) var batchCalled = false
        let queue = RecognitionQueue(
            recognize: { _, _, _, _ in XCTFail("single should not be called"); return RecognitionResult(cards: []) },
            recognizeBatch: { crops, _, _ in
                batchCalled = true
                XCTAssertEqual(crops.count, 1)
                return RecognitionResult(cards: [])
            }
        )
        queue.enqueue(image: makeImage(), isCropped: true, apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(batchCalled)
    }

    func testRetryPreservesCroppedFlag() async throws {
        nonisolated(unsafe) var batchCallCount = 0
        let queue = RecognitionQueue(
            recognize: { _, _, _, _ in XCTFail("single should not be called"); return RecognitionResult(cards: []) },
            recognizeBatch: { _, _, _ in
                batchCallCount += 1
                throw URLError(.networkConnectionLost)
            }
        )
        queue.enqueue(image: makeImage(), isCropped: true, apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(300))
        // Original attempt + 1 retry, both via batch.
        XCTAssertEqual(batchCallCount, 2)
        XCTAssertEqual(queue.failedCount, 1)
    }

    func testDefaultEnqueueIsUncropped() async throws {
        nonisolated(unsafe) var singleCalled = false
        let queue = RecognitionQueue(
            recognize: { _, _, _, _ in singleCalled = true; return RecognitionResult(cards: []) },
            recognizeBatch: { _, _, _ in XCTFail("batch should not be called"); return RecognitionResult(cards: []) }
        )
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(singleCalled)
    }

    // MARK: - Concurrency

    func testMaxConcurrentDefaultIsTwo() {
        let queue = makeFailingQueue()
        XCTAssertEqual(queue.maxConcurrent, 2)
    }

    func testConcurrencyLimitIsRespected() async throws {
        actor Counter {
            var current = 0
            var peak = 0
            func increment() { current += 1; peak = max(peak, current) }
            func decrement() { current -= 1 }
        }

        let counter = Counter()
        let queue = RecognitionQueue(recognize: { _, _, _, _ in
            await counter.increment()
            try await Task.sleep(for: .milliseconds(50))
            await counter.decrement()
            return RecognitionResult(cards: [])
        })
        queue.maxConcurrent = 2
        for _ in 0..<6 {
            queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        }
        try await Task.sleep(for: .milliseconds(500))
        let peak = await counter.peak
        XCTAssertLessThanOrEqual(peak, 2)
    }

}

// MARK: - Cancel and Capture Time

@MainActor
final class RecognitionQueueCancelTests: XCTestCase {

    func testCancelAllClearsPendingCount() async throws {
        let queue = RecognitionQueue(recognize: { _, _, _, _ in
            try await Task.sleep(for: .seconds(10))
            return RecognitionResult(cards: [])
        })
        queue.maxConcurrent = 1
        for _ in 0..<4 {
            queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        }
        queue.cancelAll()
        XCTAssertEqual(queue.pendingCount, 0)
    }

    func testCancelAllAllowsNewJobsAfterCancel() async throws {
        nonisolated(unsafe) var isCancelled = false
        let queue = RecognitionQueue(recognize: { _, _, _, _ in
            if !isCancelled {
                try await Task.sleep(for: .seconds(10))
            }
            return RecognitionResult.sample
        })
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        isCancelled = true
        queue.cancelAll()
        try await Task.sleep(for: .milliseconds(100))
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(queue.completedCount, 1)
        XCTAssertEqual(queue.pendingCount, 0)
    }

    func testCancelAllPreservesCompletedCount() async throws {
        let queue = RecognitionQueue(recognize: { _, _, _, _ in RecognitionResult.sample })
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(queue.completedCount, 1)

        let longQueue = RecognitionQueue(recognize: { _, _, _, _ in
            try await Task.sleep(for: .seconds(10))
            return RecognitionResult.sample
        })
        longQueue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        longQueue.cancelAll()
        XCTAssertEqual(longQueue.completedCount, 0)
        XCTAssertEqual(queue.completedCount, 1)
    }

    func testCancelAllPreservesFailedCount() async throws {
        let queue = makeFailingQueue()
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(queue.failedCount, 1)
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        queue.cancelAll()
        XCTAssertEqual(queue.failedCount, 1)
    }

    func testCapturedAtPreservedOnRetry() async throws {
        nonisolated(unsafe) var callCount = 0
        let queue = RecognitionQueue(recognize: { _, _, _, _ in
            callCount += 1
            if callCount == 1 { throw URLError(.networkConnectionLost) }
            return RecognitionResult.sample
        })
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(callCount, 2, "Should have been called twice (original + retry)")
        XCTAssertEqual(queue.completedCount, 1)
        XCTAssertEqual(queue.failedCount, 0)
    }
}

// MARK: - Helpers

@MainActor
private func makeFailingQueue() -> RecognitionQueue {
    RecognitionQueue(recognize: { _, _, _, _ in throw URLError(.notConnectedToInternet) })
}

private func makeImage() -> UIImage {
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10))
    return renderer.image { ctx in
        ctx.cgContext.setFillColor(UIColor.red.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
    }
}

private func makePayload(
    uploadData: Data = Data([0x01, 0x02, 0x03]),
    contentType: String = "image/jpeg",
    preferredFilenameExtension: String = "jpg"
) -> RecognitionImagePayload {
    RecognitionImagePayload(
        displayImage: makeImage(),
        uploadData: uploadData,
        contentType: contentType,
        preferredFilenameExtension: preferredFilenameExtension
    )
}

// MARK: - Retry / Clear Failed

@MainActor
final class RecognitionQueueRetryTests: XCTestCase {

    func testRetryFailedMovesJobsToPending() async throws {
        let queue = makeFailingQueue()
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(queue.failedCount, 1)
        XCTAssertEqual(queue.pendingCount, 0)

        queue.retryFailed()
        XCTAssertEqual(queue.failedCount, 0)
        XCTAssertEqual(queue.pendingCount, 1)
    }

    func testRetryFailedJobsProcessAfterRetry() async throws {
        nonisolated(unsafe) var callCount = 0
        let queue = RecognitionQueue(recognize: { _, _, _, _ in
            callCount += 1
            if callCount <= 2 { throw URLError(.networkConnectionLost) }
            return RecognitionResult.sample
        })
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(queue.failedCount, 1)

        queue.retryFailed()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(queue.failedCount, 0)
        XCTAssertEqual(queue.completedCount, 1)
    }

    func testClearFailedRemovesAllFailedJobs() async throws {
        let queue = makeFailingQueue()
        for _ in 0..<3 {
            queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(queue.failedCount, 3)

        queue.clearFailed()
        XCTAssertEqual(queue.failedCount, 0)
        XCTAssertEqual(queue.completedCount, 0)
    }

    func testRetryFailedResetsRetryCount() async throws {
        nonisolated(unsafe) var callCount = 0
        let queue = RecognitionQueue(recognize: { _, _, _, _ in
            callCount += 1
            throw URLError(.networkConnectionLost)
        })
        queue.enqueue(image: makeImage(), apiBaseURL: "http://localhost", modelContext: nil)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(callCount, 2)
        XCTAssertEqual(queue.failedCount, 1)

        queue.retryFailed()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(callCount, 4)
        XCTAssertEqual(queue.failedCount, 1)
    }
}
