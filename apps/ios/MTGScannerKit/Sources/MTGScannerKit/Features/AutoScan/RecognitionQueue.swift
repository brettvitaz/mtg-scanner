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
    /// Cards that couldn't even be prepared for recognition, so Results doesn't show them.
    private(set) var failedCount = 0
    /// Why the latest scan could not be recognized, in words for the person scanning.
    private(set) var problem: String?
    /// True for a few seconds after a problem. Cards that couldn't be prepared still explain themselves in the
    /// recognition menu later.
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

    typealias RecognizeFunction = @Sendable (Data, Bool) async throws -> OfflineScan

    /// Takes a JPEG of one card, and whether the station took the picture by itself.
    private let recognize: RecognizeFunction
    private var lastScan: OfflineSavedScan?
    private let log = Logger(subsystem: "MTGScanner", category: "OfflineRecognition")
    private var activeCount = 0
    private var pendingJobs: [Job] = []
    private var activeTasks: [UUID: Task<Void, Never>] = [:]
    private var hideProblemTask: Task<Void, Never>?

    private struct Job {
        let id: UUID = UUID()
        let payload: RecognitionImagePayload
        let modelContext: ModelContext?
        let isCropped: Bool
        let capturedAt: Date
        let photoTakenAt: Date
        let automatic: Bool
        let sessionID: UUID?
    }

    // MARK: - Init

    private static let noCardFound = "No card found"

    init(recognize: RecognizeFunction? = nil) {
        let engine = DebugOfflineEngine()
        self.recognize = recognize ?? { try await engine.recognize($0, automatic: $1) }
    }

    // MARK: - Public API

    /// - Parameter photoTakenAt: Shared by all cards cropped from one photo. `capturedAt` differs, because it
    ///   sorts them in Results.
    func enqueue(
        payload: RecognitionImagePayload,
        isCropped: Bool = false,
        modelContext: ModelContext?,
        automatic: Bool = false,
        sessionID: UUID? = nil,
        capturedAt: Date = Date(),
        photoTakenAt: Date? = nil
    ) {
        let job = Job(
            payload: payload, modelContext: modelContext, isCropped: isCropped, capturedAt: capturedAt,
            photoTakenAt: photoTakenAt ?? capturedAt, automatic: automatic, sessionID: sessionID
        )
        pendingJobs.append(job)
        pendingCount += 1
        drainIfPossible()
    }

    /// An image that can't be turned into a JPEG counts as a failed scan, so the card isn't lost without a word.
    func enqueue(
        image: UIImage,
        isCropped: Bool = false,
        modelContext: ModelContext?,
        photoTakenAt: Date = Date()
    ) {
        guard let payload = RecognitionImagePayload.generatedJPEG(from: image) else {
            failedCount += 1
            problemPhotoTakenAt = photoTakenAt
            show("The \(isCropped ? "card" : "photo") couldn’t be prepared for recognition.")
            return
        }
        enqueue(payload: payload, isCropped: isCropped, modelContext: modelContext, photoTakenAt: photoTakenAt)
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
                log.warning("Recognition failed: \(String(describing: error), privacy: .private)")
                guard !Task.isCancelled else { return }
                let card = RecognizedCard(notes: "On-device recognition failed. \(error.localizedDescription)")
                finish(OfflineScan(card: card), job: job)
                return
            }
        } else {
            scan = OfflineScan(
                card: RecognizedCard(notes: Self.noCardFound))
        }
        guard !Task.isCancelled else { return }
        finish(scan, job: job)
    }

    /// A brief error, such as one from reading the text, mustn't cost the card its name.
    private func recognizeOnPhone(_ job: Job) async throws -> OfflineScan {
        do {
            return try await recognize(job.payload.uploadData, job.automatic)
        } catch let error where !OfflineError.isDrop(error) && !OfflineError.isBuildFault(error) {
            log.warning("Trying again after: \(String(describing: error), privacy: .private)")
            guard !Task.isCancelled else { throw error }
            return try await recognize(job.payload.uploadData, job.automatic)
        }
    }

    private func finish(_ scan: OfflineScan, job: Job) {
        pendingCount -= 1
        if scan.card.title == nil {
            report(scan.card.notes ?? "The card couldn’t be recognized.", for: job)
        } else {
            clearSettledProblem(after: job)
        }
        if let context = job.modelContext {
            let item = CollectionItem(from: scan.card)
            item.attachResultEvidence(payload: job.payload)
            item.isPrintingUncertain = RecognizedCard.isLowConfidence(scan.card.confidence)
            if scan.card.title == nil { item.isNameUncertain = true }
            item.addedAt = job.capturedAt
            let earlier = lastScan?.untouchedItem(
                replacedBy: scan, capturedAt: job.capturedAt, sessionID: job.sessionID, in: context)
            let saved = earlier.map { $0.replaced(by: item, in: context) } ?? item
            if earlier == nil { context.insert(item) }
            lastScan = OfflineSavedScan(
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

    /// A success in a later photo takes an earlier problem off the screen.
    /// Another card in the same photo doesn't, because the failed one would be left unexplained.
    private func clearSettledProblem(after job: Job) {
        if let problemPhotoTakenAt, job.photoTakenAt <= problemPhotoTakenAt { return }
        hideProblem()
    }

    func clearFailed() {
        failedCount = 0
        hideProblem()
    }
}
