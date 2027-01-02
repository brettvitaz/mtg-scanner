import Foundation
import OSLog
import SwiftData
import UIKit

/// Manages asynchronous card recognition jobs for Auto Scan mode.
///
/// Accepts captured images, recognizes them on the phone up to `maxConcurrent`
/// at a time, persists each result to SwiftData, and publishes running counts for the UI.
///
/// Tries a card once more after an error. If that fails too, the card is saved as Unknown with its picture.
@MainActor
@Observable
final class RecognitionQueue {

    // MARK: - Published State

    private(set) var pendingCount = 0
    private(set) var completedCount = 0
    private(set) var failedCount = 0
    /// Why the latest scan could not be recognized, in words for the person scanning.
    private(set) var problem: String?
    /// True for a few seconds after a problem. Later, failed scans still explain themselves in the recognition menu.
    private(set) var showsProblem = false
    /// When the photo behind `problem` was taken.
    private var problemPhotoTakenAt: Date?

    // MARK: - Callbacks

    /// Called when a card is successfully identified. The callback receives each recognized card.
    var onCardIdentified: ((RecognizedCard) -> Void)?
    /// Called when a photo without a card is saved as Unknown. `onProblem` tells the person about it.
    var onPhotoWithoutCard: (() -> Void)?
    /// Called with the reason each time a problem is shown, also when it is the same one again.
    var onProblem: ((String) -> Void)?

    // MARK: - Configuration

    var maxConcurrent: Int = 2
    var problemDuration: Duration = .seconds(4)

    // MARK: - Private

    typealias RecognizeFunction = @Sendable (Data, String, String, String) async throws -> RecognitionResult
    typealias CroppedBatch = [(data: Data, filename: String)]
    typealias RecognizeBatchFunction = @Sendable (CroppedBatch, String, String) async throws -> RecognitionResult

    private let recognize: RecognizeFunction
    private let recognizeOffline: @Sendable (Data, Bool) async throws -> OfflineScan
    private var lastOffline: OfflineSavedScan?
    private let offlineLog = Logger(subsystem: "MTGScanner", category: "OfflineRecognition")
    private let recognizeBatch: RecognizeBatchFunction
    private var activeCount = 0
    private var pendingJobs: [Job] = []
    private var failedJobs: [Job] = []
    private var activeTasks: [UUID: Task<Void, Never>] = [:]
    private var hideProblemTask: Task<Void, Never>?

    private struct Job {
        let id: UUID = UUID()
        let payload: RecognitionImagePayload
        let filename: String
        let apiBaseURL: String
        let modelContext: ModelContext?
        let isCropped: Bool
        let capturedAt: Date
        let photoTakenAt: Date
        let offlineStation: Bool
        let automatic: Bool
        let sessionID: UUID?
        var retryCount: Int = 0
    }

    // MARK: - Init

    private static let defaultRecognize: RecognizeFunction = { data, filename, contentType, baseURL in
        try await APIClient().recognizeImage(
            data: data, filename: filename, contentType: contentType, baseURL: baseURL
        )
    }

    private static let noCardFound = "No card found"

    private static let defaultRecognizeBatch: RecognizeBatchFunction = { crops, contentType, baseURL in
        try await APIClient().recognizeBatch(crops: crops, contentType: contentType, baseURL: baseURL)
    }

    init(
        recognize: @escaping RecognizeFunction = RecognitionQueue.defaultRecognize,
        recognizeBatch: @escaping RecognizeBatchFunction = RecognitionQueue.defaultRecognizeBatch,
        recognizeOffline: (@Sendable (Data, Bool) async throws -> OfflineScan)? = nil
    ) {
        self.recognize = recognize
        self.recognizeBatch = recognizeBatch
        let engine = DebugOfflineEngine()
        self.recognizeOffline = recognizeOffline ?? { try await engine.recognize($0, automatic: $1) }
    }

    // MARK: - Public API

    /// - Parameter photoTakenAt: Shared by all cards cropped from one photo. `capturedAt` differs, because it
    ///   sorts them in Results.
    func enqueue(
        payload: RecognitionImagePayload,
        isCropped: Bool = false,
        apiBaseURL: String,
        modelContext: ModelContext?,
        offlineStation: Bool = false,
        automatic: Bool = false,
        sessionID: UUID? = nil,
        capturedAt: Date = Date(),
        photoTakenAt: Date? = nil
    ) {
        let filename = "scan-\(UUID().uuidString.prefix(8)).\(payload.preferredFilenameExtension)"
        let job = Job(
            payload: payload, filename: filename, apiBaseURL: apiBaseURL,
            modelContext: modelContext, isCropped: isCropped, capturedAt: capturedAt,
            photoTakenAt: photoTakenAt ?? capturedAt, offlineStation: offlineStation, automatic: automatic,
            sessionID: sessionID
        )
        pendingJobs.append(job)
        pendingCount += 1
        drainIfPossible()
    }

    /// An image that can't be turned into a JPEG counts as a failed scan, so the card isn't lost without a word.
    func enqueue(
        image: UIImage,
        isCropped: Bool = false,
        apiBaseURL: String,
        modelContext: ModelContext?,
        offlineStation: Bool = false,
        photoTakenAt: Date = Date()
    ) {
        guard let payload = RecognitionImagePayload.generatedJPEG(from: image) else {
            failedCount += 1
            problemPhotoTakenAt = photoTakenAt
            show("The \(isCropped ? "card" : "photo") couldn’t be prepared for recognition.")
            return
        }
        enqueue(
            payload: payload, isCropped: isCropped, apiBaseURL: apiBaseURL, modelContext: modelContext,
            offlineStation: offlineStation, photoTakenAt: photoTakenAt
        )
    }

    func cancelAll() {
        pendingJobs.removeAll()
        for (_, task) in activeTasks { task.cancel() }
        activeTasks.removeAll()
        pendingCount = 0
        // activeCount decrements naturally as cancelled tasks run their defer blocks.
    }

    // MARK: - Private Queue Management

    private func drainIfPossible() {
        while activeCount < maxConcurrent, !pendingJobs.isEmpty {
            let job = pendingJobs.removeFirst()
            activeCount += 1
            let task = Task { await process(job: job) }
            activeTasks[job.id] = task
        }
    }

    private func process(job: Job) async {
        defer {
            activeTasks.removeValue(forKey: job.id)
            activeCount -= 1
            if !Task.isCancelled {
                drainIfPossible()
            }
        }

        guard !Task.isCancelled else { return }

        if job.offlineStation {
            await processOffline(job: job)
            return
        }

        let uploadData = job.payload.uploadData
        let contentType = job.payload.contentType
        guard !uploadData.isEmpty else {
            fail(job, saying: "The photo was empty.")
            return
        }

        do {
            let result = try await callAPI(data: uploadData, contentType: contentType, job: job)
            guard !Task.isCancelled else { return }
            guard !result.cards.isEmpty else {
                fail(job, saying: Self.noCardFound)
                return
            }
            persist(result: result, modelContext: job.modelContext, capturedAt: job.capturedAt)
            pendingCount -= 1
            completedCount += 1
            clearSettledProblem(after: job)
        } catch {
            guard !Task.isCancelled else { return }
            handleFailure(job: job, error: error)
        }
    }

    private func processOffline(job: Job) async {
        let scan: OfflineScan
        if job.isCropped {
            do {
                scan = try await recognizeOnPhone(job)
            } catch let error where OfflineError.isDrop(error) {
                // The station takes another picture when a card lands or is nudged flat, so drop this one quietly.
                guard !Task.isCancelled else { return }
                pendingCount -= 1
                return
            } catch {
                offlineLog.warning("Offline recognition failed: \(String(describing: error), privacy: .private)")
                guard !Task.isCancelled else { return }
                let card = RecognizedCard(notes: "On-device recognition failed. \(error.localizedDescription)")
                finishOffline(OfflineScan(card: card), job: job)
                return
            }
        } else {
            scan = OfflineScan(
                card: RecognizedCard(notes: Self.noCardFound))
        }
        guard !Task.isCancelled else { return }
        finishOffline(scan, job: job)
    }

    /// A brief error, such as one from reading the text, mustn't cost the card its name.
    private func recognizeOnPhone(_ job: Job) async throws -> OfflineScan {
        do {
            return try await recognizeOffline(job.payload.uploadData, job.automatic)
        } catch let error where !OfflineError.isDrop(error) && !OfflineError.isBuildFault(error) {
            offlineLog.warning("Trying again after: \(String(describing: error), privacy: .private)")
            guard !Task.isCancelled else { throw error }
            return try await recognizeOffline(job.payload.uploadData, job.automatic)
        }
    }

    private func finishOffline(_ scan: OfflineScan, job: Job) {
        pendingCount -= 1
        if scan.card.title == nil {
            report(scan.card.notes ?? "The card couldn’t be recognized.", for: job)
        } else {
            clearSettledProblem(after: job)
        }
        if let context = job.modelContext {
            let item = CollectionItem(from: scan.card)
            item.attachOfflineResultEvidence(payload: job.payload)
            item.isPrintingUncertain = RecognizedCard.isLowConfidence(scan.card.confidence)
            if scan.card.title == nil { item.isNameUncertain = true }
            item.addedAt = job.capturedAt
            let earlier = lastOffline?.untouchedItem(
                replacedBy: scan, capturedAt: job.capturedAt, sessionID: job.sessionID, in: context)
            let saved = earlier.map { $0.replaced(by: item, in: context) } ?? item
            if earlier == nil { context.insert(item) }
            lastOffline = OfflineSavedScan(
                id: scan.id, item: saved, capturedAt: job.capturedAt, sessionID: job.sessionID)
            // A replaced card was already counted and announced.
            guard earlier == nil else { return }
            if job.isCropped { onCardIdentified?(scan.card) } else { onPhotoWithoutCard?() }
        }
        completedCount += 1
    }

    private func report(_ reason: String, for job: Job) {
        problemPhotoTakenAt = job.photoTakenAt
        show(reason)
    }

    private func show(_ reason: String) {
        problem = reason
        showsProblem = true
        hideProblemTask?.cancel()
        hideProblemTask = Task { [weak self, problemDuration] in
            try? await Task.sleep(for: problemDuration)
            guard !Task.isCancelled else { return }
            self?.hideProblem()
        }
        onProblem?(reason)
    }

    /// Takes the message off the capture screen. Failed scans keep their reason for the recognition menu.
    func hideProblem() {
        hideProblemTask?.cancel()
        showsProblem = false
        if failedCount == 0 { problem = nil }
    }

    private func fail(_ job: Job, saying reason: String) {
        pendingCount -= 1
        failedJobs.append(job)
        failedCount += 1
        report(reason, for: job)
    }

    /// A success in a later photo takes an earlier problem off the screen.
    /// Another card in the same photo doesn't, because the failed one would be left unexplained.
    private func clearSettledProblem(after job: Job) {
        if let problemPhotoTakenAt, job.photoTakenAt <= problemPhotoTakenAt { return }
        hideProblem()
    }

    private func handleFailure(job: Job, error: Error) {
        if job.retryCount < 1 {
            var retried = job
            retried.retryCount += 1
            // Re-insert at front to retry before new work.
            pendingJobs.insert(retried, at: 0)
        } else {
            fail(job, saying: RecognitionProblem.message(for: error))
        }
    }

    func retryFailed() {
        let jobs = failedJobs
        failedJobs.removeAll()
        failedCount = 0
        hideProblem()
        for var job in jobs {
            job.retryCount = 0
            pendingJobs.append(job)
            pendingCount += 1
        }
        drainIfPossible()
    }

    func clearFailed() {
        failedJobs.removeAll()
        failedCount = 0
        hideProblem()
    }

    private func callAPI(data: Data, contentType: String, job: Job) async throws -> RecognitionResult {
        if job.isCropped {
            return try await recognizeBatch(
                [(data: data, filename: job.filename)],
                contentType,
                job.apiBaseURL
            )
        }
        return try await recognize(data, job.filename, contentType, job.apiBaseURL)
    }

    private func persist(result: RecognitionResult, modelContext: ModelContext?, capturedAt: Date) {
        guard let modelContext else { return }
        for card in result.cards {
            let item = CollectionItem(from: card, correction: nil)
            item.attachResultEvidence(from: card)
            item.isPrintingUncertain = RecognizedCard.isLowConfidence(card.confidence)
            item.addedAt = capturedAt
            modelContext.insert(item)
            onCardIdentified?(card)
        }
    }
}
