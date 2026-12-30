import AVFoundation
import Foundation
import SwiftData
import UIKit

/// State machine for the Auto Scan mode.
///
/// Observes `CardPresenceTracker` for new-card signals, runs a configurable settle
/// timer to wait for the card to stop moving, triggers a still-photo capture, then
/// enqueues the image for asynchronous recognition via `RecognitionQueue`.
///
/// State transitions:
/// ```
/// watching  ──(new card signal)──► settling
/// settling  ──(timer fires)──────► capturing ──► watching
/// settling  ──(new signal)───────► (ignored — timer keeps running)
/// ```
@MainActor
@Observable
final class AutoScanViewModel {

    // MARK: - State

    enum CaptureState {
        case watching
        case settling
        case capturing
    }

    private(set) var isTrackerReady = false
    private(set) var captureFailure: String?
    var isPausedForZoom: Bool { isActive && (isZoomMoving || isZoomSettling) }
    private(set) var completionSequence = 0
    let feedback = CaptureFeedback()

    private(set) var isActive = false
    private(set) var captureState: CaptureState = .watching
    private(set) var statusMessage = "Tap Start to begin."
    private(set) var lastCroppedImage: UIImage?
    private(set) var isCalibrated = false
    var detectionZone: DetectionZone? {
        didSet { presenceTracker.setZone(detectionZone) }
    }

    /// The zoom the camera reports; cards look smaller at low zoom.
    var zoomFactor: CGFloat = 1 {
        didSet { presenceTracker.setZoomFactor(zoomFactor) }
    }

    // MARK: - Child Objects

    let presenceTracker: CardPresenceTracker
    let recognitionQueue: RecognitionQueue
    let identifiedCardsViewModel: IdentifiedCardsViewModel

    // MARK: - Configuration

    var captureDelay: TimeInterval = 2.0

    // MARK: - Wiring (set by ScanView after init)

    weak var captureCoordinator: CameraCaptureCoordinator?
    weak var appModel: AppModel?
    var modelContext: ModelContext?
    var apiBaseURL: String = ""
#if DEBUG
    var debugSaveRawCapturesToPhotoLibrary = false
    var rawCaptureSaver: RawCaptureSaving = RawCaptureDebugSaver()
#endif

    // MARK: - Private

    private(set) var scanSessionID = UUID()
    private var captureOperationID: UUID?
    private var preservedCaptureSessionID: UUID?
    private var isSceneActive = true
    var isZoomMoving = false {
        didSet { zoomMotionDidChange(from: oldValue) }
    }
    private var isZoomSettling = false
    private var zoomSettlementTask: Task<Void, Never>?
    var canChangeZoom: Bool { captureOperationID == nil && isSceneActive }
    var canCaptureManually: Bool { canChangeZoom && !isZoomMoving }
    private var capturePhoto: (@MainActor () async -> RecognitionImagePayload?)?
    private(set) var captureFocusPoint: CGPoint?
    var captureFocusedPhoto: (@MainActor (CGPoint?) async -> CameraCaptureResult)?
    private var detectBox: (@Sendable (CGImage) async -> CGRect?)?
    private var settleTask: Task<Void, Never>?
    private let cropImage: @Sendable (UIImage, CardCropHint?) async -> CardCropResult

    private struct CropResult {
        let image: UIImage?
        let boundingBox: CGRect?
    }

    // MARK: - Init

    init(detectorProvider: @escaping () -> YOLOCardDetector? = YOLOCardDetector.init,
         burstConfiguration: MotionBurstConfiguration = .balanced) {
        presenceTracker = CardPresenceTracker(
            detectorProvider: detectorProvider,
            burstConfiguration: burstConfiguration
        )
        recognitionQueue = RecognitionQueue()
        identifiedCardsViewModel = IdentifiedCardsViewModel()
        let service = CardCropService()
        cropImage = { image, hint in await service.detectAndCrop(image: image, hint: hint) }
        setupSignalHandler()
        setupRecognitionCallback()
    }

    /// Designated initialiser for testing — allows injecting a custom `RecognitionQueue` and crop function.
    init(
        detectorProvider: @escaping () -> YOLOCardDetector? = YOLOCardDetector.init,
        recognitionQueue: RecognitionQueue,
        presenceTracker: CardPresenceTracker? = nil,
        identifiedCardsViewModel: IdentifiedCardsViewModel? = nil,
        capturePhoto: (@MainActor () async -> RecognitionImagePayload?)? = nil,
        detectBox: (@Sendable (CGImage) async -> CGRect?)? = nil,
        cropImage: @escaping @Sendable (UIImage, CardCropHint?) async -> CardCropResult = {
            await CardCropService().detectAndCrop(image: $0, hint: $1)
        }
    ) {
        self.presenceTracker = presenceTracker ?? CardPresenceTracker(detectorProvider: detectorProvider)
        self.recognitionQueue = recognitionQueue
        self.identifiedCardsViewModel = identifiedCardsViewModel ?? IdentifiedCardsViewModel()
        self.detectBox = detectBox
        self.capturePhoto = capturePhoto
        self.cropImage = cropImage
        setupSignalHandler()
        setupRecognitionCallback()
    }

    convenience init(detector: YOLOCardDetector?) {
        self.init(detectorProvider: { detector })
    }

    private func setupSignalHandler() {
        presenceTracker.onReadinessChanged = { [weak self] ready, session in
            guard let self, isSceneActive, session == scanSessionID else { return }
            isTrackerReady = ready
        }
        presenceTracker.onNewCardSignal = { [weak self] boundingBox, sessionID in
            Task { @MainActor [weak self] in
                self?.handleNewCardSignal(boundingBox: boundingBox, sessionID: sessionID)
            }
        }
    }

    private func setupRecognitionCallback() {
        recognitionQueue.onCardIdentified = { [weak self] card in
            guard let self else { return }
            appModel?.recordScannedCard()
            guard appModel?.showRecognitionNotifications ?? true else { return }
            let identifiedCard = IdentifiedCard(from: card)
            identifiedCardsViewModel.addCard(identifiedCard)
            feedback.recognized(identifiedCard) { [weak self] in
                self?.appModel?.showRecognitionNotifications ?? true
            }
        }
    }

    // MARK: - Controls

    func start() {
        guard !isActive, !isZoomMoving, isSceneActive else { return }
        resetSession()
        isActive = true
        captureFailure = nil
        captureState = .watching
        statusMessage = "Watching for cards…"
    }

    /// Stops new captures while allowing the accepted photo and crop to finish.
    func pauseForNavigation() {
        captureCoordinator?.cancelZoom()
        preserveAcceptedCapture()
        resetScanningState()
    }

    /// Discard the old framing baseline while retaining the started Station activity.
    func prepareForZoomChange(from current: CGFloat, to applied: CGFloat) -> Bool {
        guard canChangeZoom else { return false }
        guard current != applied, isActive, !isZoomMoving else { return true }
        settleTask?.cancel()
        settleTask = nil
        captureState = .watching
        captureFailure = nil
        resetSession()
        return true
    }

    func updateNotificationPreference(_ enabled: Bool) {
        if !enabled {
            identifiedCardsViewModel.clearAll()
            feedback.cancelRecognition()
        }
    }

    func stop() {
        captureCoordinator?.cancelZoom()
        preservedCaptureSessionID = nil
        settleTask?.cancel()
        settleTask = nil
        resetScanningState()
    }

    private func resetScanningState() {
        cancelZoomSettlement()
        isActive = false
        captureFailure = nil
        captureState = .watching
        lastCroppedImage = nil
        statusMessage = "Tap Start to begin."
        identifiedCardsViewModel.clearAll()
        resetSession()
    }

    private func resetSession() {
        captureFocusPoint = nil
        scanSessionID = UUID()
        isTrackerReady = false
        detectionZone = nil
        isCalibrated = false
        presenceTracker.resetSession(scanSessionID)
    }

    /// Captures immediately, including when automatic scanning is stopped.
    func captureManually() {
        guard canCaptureManually else { return }
        cancelZoomSettlement()
        settleTask?.cancel()
        settleTask = nil
        let sessionID = scanSessionID
        let operationID = beginCapture()
        Task { [weak self] in
            await self?.performCapture(sessionID: sessionID, operationID: operationID)
        }
    }

    func cancelRecognition() {
        recognitionQueue.cancelAll()
    }

    /// Resets the detection zone calibration, reverting to default (full frame) detection.
    func resetDetectionZone() {
        presenceTracker.resetZone()
        detectionZone = nil
        isCalibrated = false
    }

    /// Updates the motion burst detection configuration.
    func updateMotionBurstConfiguration(_ configuration: MotionBurstConfiguration) {
        presenceTracker.burstConfiguration = configuration
    }

    // MARK: - Frame Forwarding

    /// Forward camera frames to the presence tracker while active.
    ///
    /// Sampling continues during capture preparation to learn the next baseline without
    /// delaying Ready. The tracker cannot emit another arrival until capture acknowledgement.
    func processFrame(_ sampleBuffer: CMSampleBuffer) {
        guard isSceneActive, isActive, !isPausedForZoom, captureFailure == nil, !isZoomMoving else { return }
        presenceTracker.processFrame(sampleBuffer, allowCapture: captureState == .watching && canCaptureManually)
    }

    // MARK: - State Machine

    private func handleNewCardSignal(boundingBox: CGRect?, sessionID: UUID) {
        guard isActive, !isPausedForZoom, captureFailure == nil, sessionID == scanSessionID,
              boundingBox != nil, canCaptureManually else { return }
        isTrackerReady = true // A validated tracker signal is emitted only after baseline learning.
        switch captureState {
        case .watching:
            captureFocusPoint = CameraFocus.point(fromYOLOBox: boundingBox)
            if let captureFocusPoint { captureCoordinator?.focus(on: captureFocusPoint) }
            startSettleTimer()
        case .settling, .capturing:
            // Timer is already running (settling) or capture is in progress — don't interrupt.
            break
        }
    }

    private func startSettleTimer() {
        captureState = .settling
        statusMessage = "Card detected — settling…"
        settleTask?.cancel()
        let sessionID = scanSessionID
        settleTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(captureDelay))
            guard !Task.isCancelled, isActive, sessionID == scanSessionID, canCaptureManually else { return }
            let operationID = beginCapture()
            await performCapture(sessionID: sessionID, operationID: operationID, requiresCard: true)
        }
    }

    private func beginCapture() -> UUID {
        let operationID = UUID()
        captureOperationID = operationID
        captureFailure = nil
        captureState = .capturing
        statusMessage = "Capturing…"
        return operationID
    }

    /// - Parameter requiresCard: Automatic captures drop a photo with no card in it; manual ones keep it.
    private func performCapture(sessionID: UUID, operationID: UUID, requiresCard: Bool = false) async {
        guard acceptsCapture(from: sessionID) else {
            releaseCapture(operationID)
            return
        }
        let offlineStation = stationUsesOfflineRecognition
        let result = await captureResult()
        guard acceptsCapture(from: sessionID) else {
            releaseCapture(operationID)
            return
        }
        switch result {
        case .success(let payload):
            let kept = await processAutoCapturedPayload(
                payload, sessionID: sessionID, offlineStation: offlineStation, requiresCard: requiresCard
            )
            let completedInSession = sessionID == scanSessionID
            // Acknowledge on the real tracker queue before releasing the accepted operation.
            await presenceTracker.finishRearming()
            releaseCapture(operationID)
            guard kept, completedInSession, sessionID == scanSessionID else { return }
            completionSequence += 1
            let ready = isActive && canCaptureManually && isTrackerReady
            feedback.completed(ready: ready)
        case .failure(let failure):
            releaseCapture(operationID)
            guard sessionID == scanSessionID else { return }
            if isActive { presenceTracker.markCaptured() }
            captureState = .watching
            captureFailure = failure.message
            statusMessage = failure.message
        }
    }

    private func releaseCapture(_ operationID: UUID) {
        guard captureOperationID == operationID else { return }
        captureOperationID = nil
        preservedCaptureSessionID = nil
    }

    private func captureResult(matchesPreview: Bool = false) async -> CameraCaptureResult {
        if let captureFocusedPhoto { return await captureFocusedPhoto(captureFocusPoint) }
        if let capturePhoto {
            return await capturePhoto().map { .success($0) } ?? .failure(.unavailable)
        }
        return await captureCoordinator?.captureFocusedPhoto(
            focusPoint: captureFocusPoint, matchesPreview: matchesPreview
        ) ?? .failure(.unavailable)
    }

    private func acceptsCapture(from sessionID: UUID) -> Bool {
        sessionID == scanSessionID || sessionID == preservedCaptureSessionID
    }

    private func acknowledgeCapture(boundingBox: CGRect?) {
        guard let box = boundingBox, !isCalibrated else {
            presenceTracker.markCaptured()
            return
        }
        let calibratedZone = DetectionZone.calibrated(fromYOLO: box)
        presenceTracker.markCapturedAndSetZone(calibratedZone)
        detectionZone = calibratedZone
        isCalibrated = true
    }
}

// MARK: - Station presentation
extension AutoScanViewModel {
    enum StationStatus: String {
        case preparing = "Preparing", ready = "Ready", settling = "Settling", capturing = "Capturing"
        case stopped = "Stopped", paused = "Paused"

        var symbol: String {
            switch self {
            case .preparing: "hourglass"
            case .ready: "checkmark.circle"
            case .settling: "hourglass"
            case .capturing: "camera.fill"
            case .stopped: "stop.circle"
            case .paused: "pause.circle"
            }
        }
    }

    var stationStatus: StationStatus {
        if captureOperationID != nil { return .capturing }
        if isActive && !isSceneActive { return .paused }
        if isPausedForZoom || captureFailure != nil { return .paused }
        guard isActive else { return .stopped }
        if captureState == .settling { return .settling }
        return isTrackerReady ? .ready : .preparing
    }
}

// MARK: - Station recognition preparation
extension AutoScanViewModel {
    func processAutoCapturedPayload(_ payload: RecognitionImagePayload) async {
        _ = await processAutoCapturedPayload(
            payload, sessionID: scanSessionID, offlineStation: stationUsesOfflineRecognition, requiresCard: false
        )
    }

    /// Returns `false` when the photo was dropped because it shows no card.
    private func processAutoCapturedPayload(
        _ payload: RecognitionImagePayload, sessionID: UUID, offlineStation: Bool, requiresCard: Bool
    ) async -> Bool {
#if DEBUG
        await saveRawCaptureIfEnabled(payload)
#endif
        guard acceptsCapture(from: sessionID) else { return true }
        let result = await cropCapturedPayload(payload, requiresCard: requiresCard)
        guard acceptsCapture(from: sessionID) else { return true }
        if requiresCard, !(result.boundingBox.map { StationCardSearch.isCardSized($0, zoom: zoomFactor) } ?? false) {
            resumeWatchingWithoutScan(sessionID: sessionID)
            return false
        }
        enqueueAfterCapture(
            payload: payload, cropped: result.image, offlineStation: offlineStation, automatic: requiresCard
        )
        guard sessionID == scanSessionID else { return true }
        lastCroppedImage = result.image
        if isActive { acknowledgeCapture(boundingBox: result.boundingBox) }
        captureState = .watching
        statusMessage = isActive ? "Captured! Watching for next card…" : "Captured! Tap Start to begin auto scan."
        return true
    }

    private func resumeWatchingWithoutScan(sessionID: UUID) {
        guard sessionID == scanSessionID else { return }
        presenceTracker.markCaptured()
        captureState = .watching
        statusMessage = "Watching for cards…"
    }
}

// MARK: - Table recognition preparation
extension AutoScanViewModel {
    func captureTablePhoto(cropEnabled: Bool) async -> String? {
        guard canCaptureManually else { return nil }
        let operationID = beginCapture()
        defer { releaseCapture(operationID) }
        switch await captureResult(matchesPreview: true) {
        case .success(let payload):
#if DEBUG
            await saveRawCaptureIfEnabled(payload)
#endif
            await enqueueCapturedImage(payload, cropEnabled: cropEnabled)
            return nil
        case .failure(let failure):
            return failure.message
        }
    }

    // MARK: - Standard Scan Enqueue

    /// Crops `image` off-main and enqueues the resulting crops (or the full image) for recognition.
    ///
    /// Called by scan mode after a manual capture. Runs Vision detection
    /// on a detached background task to avoid blocking the main actor.
    @MainActor
    func enqueueCapturedImage(_ payload: RecognitionImagePayload, cropEnabled: Bool) async {
        let image = payload.displayImage
        lastCroppedImage = image
        if cropEnabled {
            let detectCrops = cropImage
            let crops = await Task.detached(priority: .userInitiated) {
                await detectCrops(image, nil)
            }.value
            if crops.crops.isEmpty {
                recognitionQueue.enqueue(
                    payload: payload, isCropped: false, apiBaseURL: apiBaseURL, modelContext: modelContext
                )
                return
            }

            for crop in crops.crops {
                guard let cropPayload = RecognitionImagePayload.generatedJPEG(from: crop) else { continue }
                recognitionQueue.enqueue(
                    payload: cropPayload, isCropped: true, apiBaseURL: apiBaseURL, modelContext: modelContext
                )
            }
        } else {
            recognitionQueue.enqueue(
                payload: payload, isCropped: false, apiBaseURL: apiBaseURL, modelContext: modelContext
            )
        }
    }

    @MainActor
    func enqueueCapturedImage(_ image: UIImage, cropEnabled: Bool) async {
        guard let payload = RecognitionImagePayload.generatedJPEG(from: image) else { return }
        await enqueueCapturedImage(payload, cropEnabled: cropEnabled)
    }

#if DEBUG
    @MainActor
    func saveRawCaptureIfEnabled(_ payload: RecognitionImagePayload) async {
        guard debugSaveRawCapturesToPhotoLibrary else { return }
        await rawCaptureSaver.saveRawCapture(payload)
    }
#endif

}

// MARK: - Crop Helpers
private extension AutoScanViewModel {
    private func cropCapturedPayload(_ payload: RecognitionImagePayload, requiresCard: Bool) async -> CropResult {
        let uprightImage = AutoScanCropHelper.normalizedImage(payload.displayImage)
        guard let cgImage = uprightImage.cgImage else {
            return CropResult(image: nil, boundingBox: nil)
        }
        let box = if let detectBox {
            await detectBox(cgImage)
        } else {
            await presenceTracker.detectBestBox(in: cgImage, requiresCardSize: requiresCard)
        }
        guard let box else {
            return CropResult(image: nil, boundingBox: nil)
        }
        let hint = CardCropHint(yoloBoxTopLeft: box, preferSingleCrop: true)
        let cropResult = await cropImage(uprightImage, hint)
        let cropped = cropResult.crops.first
        return CropResult(image: cropped, boundingBox: box)
    }

    var stationUsesOfflineRecognition: Bool {
#if DEBUG
        appModel?.debugOfflineStationRecognition ?? false
#else
        false
#endif
    }

    func enqueueAfterCapture(
        payload: RecognitionImagePayload, cropped: UIImage?, offlineStation: Bool, automatic: Bool
    ) {
        let crop = cropped.flatMap(RecognitionImagePayload.generatedJPEG(from:))
        recognitionQueue.enqueue(
            payload: crop ?? payload, isCropped: crop != nil, apiBaseURL: apiBaseURL,
            modelContext: modelContext, offlineStation: offlineStation, automatic: automatic
        )
    }
}

// MARK: - Post-zoom settling
private extension AutoScanViewModel {
    func zoomMotionDidChange(from wasMoving: Bool) {
        guard wasMoving != isZoomMoving else { return }
        cancelZoomSettlement()
        guard !isZoomMoving, isActive, isSceneActive else { return }
        isZoomSettling = true
        let sessionID = scanSessionID
        zoomSettlementTask = Task { [weak self] in
            // Focus/exposure and residual framing changes must not become card-arrival motion.
            try? await Task.sleep(for: .milliseconds(750))
            guard !Task.isCancelled, let self, isActive, !isZoomMoving,
                  scanSessionID == sessionID else { return }
            resetSession()
            let baselineSession = scanSessionID
            await presenceTracker.finishRearming()
            guard !Task.isCancelled, isActive, !isZoomMoving,
                  scanSessionID == baselineSession else { return }
            isZoomSettling = false
            zoomSettlementTask = nil
        }
    }

    func cancelZoomSettlement() {
        zoomSettlementTask?.cancel()
        zoomSettlementTask = nil
        isZoomSettling = false
    }
}

// MARK: - Scene lifecycle
extension AutoScanViewModel {
    /// Suspend authorization before the root stops the camera; resume with a new learned reference.
    func setSceneActive(_ active: Bool) {
        guard isSceneActive != active else { return }
        isSceneActive = active
        if !active {
            captureCoordinator?.cancelZoom()
            cancelZoomSettlement()
            preserveAcceptedCapture()
            captureState = .watching
        }
        resetSession()
    }

    private func preserveAcceptedCapture() {
        if captureOperationID == nil {
            settleTask?.cancel()
        } else if preservedCaptureSessionID == nil {
            preservedCaptureSessionID = scanSessionID
        }
        settleTask = nil
    }

}
