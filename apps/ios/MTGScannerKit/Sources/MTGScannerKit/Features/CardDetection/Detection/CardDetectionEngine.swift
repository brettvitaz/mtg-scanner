import AVFoundation
import CoreGraphics
import Vision

/// Processes live camera frames and detects MTG card-shaped rectangles.
///
/// Threading model:
/// - `processFrame(_:)` is called from the camera queue.
/// - Vision requests execute synchronously on a dedicated serial Vision queue.
/// - Frame dropping: while a frame is in progress, incoming frames are discarded instead of queued.
/// - Results are dispatched to the main queue via `onDetection`.
///
/// Detection paths:
/// - Scan mode: LiveRectangleSearch filtered by RectangleFilter and validated by YOLO.
/// - Auto mode: YOLO card detection for the scanning-station flow.
public final class CardDetectionEngine: @unchecked Sendable {

    // MARK: - Properties

    /// Guarded by `visionQueue`; read and written only through `syncOnVisionQueue`.
    private var detectionMode: DetectionMode = .scan

    /// Guarded by `visionQueue`; reset in the same critical section as scan validation state.
    private var isLandscape: Bool = false

    // Loaded lazily so start-up time is not impacted if Auto Scan is not used.
    private lazy var yoloDetector: YOLOCardDetector? = YOLOCardDetector()

    /// Called on the main queue with the latest detected cards after each processed frame.
    public var onDetection: (([DetectedCard]) -> Void)?

    private let visionQueue = DispatchQueue(label: "com.mtgscanner.vision", qos: .userInitiated)
    private let visionQueueKey = DispatchSpecificKey<Void>()
    private let yoloQueue = DispatchQueue(label: "com.mtgscanner.yolo", qos: .userInitiated)
    /// Taken before a frame is queued and given back when it is done.
    private let frameSlot = DispatchSemaphore(value: 1)
    /// Guarded by visionQueue — stabilizes detections with EMA smoothing + hysteresis.
    private var tracker = CardDetectionEngine.tracker(for: .scan)
    /// Guarded by visionQueue — caches throttled YOLO validation for scan mode.
    private var scanYOLOValidationState = ScanYOLOValidationState()
    /// Guarded by visionQueue — remembers the cards found in parts of recent frames.
    private var rectangleSearch = LiveRectangleSearch()

    #if DEBUG
    var debugScanFrameCount = 0
    private let timings = FrameTimings()
    #endif

    public init() {
        visionQueue.setSpecific(key: visionQueueKey, value: ())
    }

    // MARK: - Frame Processing

    public func processFrame(_ sampleBuffer: CMSampleBuffer) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        process(pixelBuffer, timestamp: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds)
    }

    func process(_ pixelBuffer: CVPixelBuffer, timestamp: TimeInterval) {
        guard frameSlot.wait(timeout: .now()) == .success else {
            #if DEBUG
            timings.recordSkippedFrame()
            #endif
            return
        }
        let sendablePixelBuffer = SendablePixelBuffer(buffer: pixelBuffer)
        let arrival = ContinuousClock.now
        visionQueue.async { [weak self, frameSlot] in
            defer { frameSlot.signal() }
            self?.processNow(sendablePixelBuffer.buffer, timestamp: timestamp, arrival: arrival)
        }
    }

    private func processNow(_ pixelBuffer: CVPixelBuffer, timestamp: TimeInterval, arrival: ContinuousClock.Instant) {
        #if DEBUG
        timings.record(.wait, since: arrival)
        let start = ContinuousClock.now
        #endif
        let raw = detect(in: pixelBuffer, timestamp: timestamp, mode: detectionMode, isLandscape: isLandscape)
        let cards = tracker.update(detections: raw)
        #if DEBUG
        timings.record(.frame, since: start)
        if let summary = timings.nextSummary() { print(summary) }
        #endif
        DispatchQueue.main.async { [weak self] in
            self?.onDetection?(cards)
        }
    }

    public func updateDetectionMode(_ mode: DetectionMode) {
        syncOnVisionQueue {
            guard detectionMode != mode else { return }
            detectionMode = mode
            scanYOLOValidationState.reset()
            rectangleSearch = LiveRectangleSearch()
            tracker = Self.tracker(for: mode)
        }
    }

    /// In Table mode a small card may show in only one part of the picture, which is searched every few frames.
    /// Its outline has to outlast two missed looks. Station looks at the whole picture in every frame.
    private static func tracker(for mode: DetectionMode) -> CardTracker {
        let tracker = CardTracker()
        if mode == .scan {
            tracker.gracePeriod = LiveRectangleSearch.parts.count * 2
            tracker.dropFrames = tracker.gracePeriod
        }
        return tracker
    }

    func updateIsLandscape(_ isLandscape: Bool) {
        syncOnVisionQueue {
            guard self.isLandscape != isLandscape else { return }
            self.isLandscape = isLandscape
            scanYOLOValidationState.reset()
        }
    }

    /// Current detection mode (scan or auto).
    var currentDetectionMode: DetectionMode {
        syncOnVisionQueue { detectionMode }
    }

    // MARK: - Private Detection

    private func detect(
        in pixelBuffer: CVPixelBuffer,
        timestamp: TimeInterval,
        mode: DetectionMode,
        isLandscape: Bool
    ) -> [DetectedCard] {
        switch mode {
        case .scan:
            return detectScanCards(pixelBuffer: pixelBuffer, timestamp: timestamp, isLandscape: isLandscape)
        case .auto:
            return detectAutoScanCard(pixelBuffer: pixelBuffer, timestamp: timestamp)
        }
    }

    private func syncOnVisionQueue<T>(_ work: () -> T) -> T {
        if DispatchQueue.getSpecific(key: visionQueueKey) != nil {
            return work()
        }
        return visionQueue.sync(execute: work)
    }

    // MARK: - Rectangle Scan Detection

    private func detectScanCards(
        pixelBuffer: CVPixelBuffer,
        timestamp: TimeInterval,
        isLandscape: Bool
    ) -> [DetectedCard] {
        #if DEBUG
        let start = ContinuousClock.now
        #endif
        let modelCards = scanYOLOValidationState.boxes
        let finds = rectangleSearch.finds(
            in: pixelBuffer, at: timestamp, isLandscape: isLandscape, modelCards: modelCards)
        let observations = finds.map(\.observation)
        #if DEBUG
        timings.record(.search, since: start)
        #endif
        let filterResult = RectangleFilter().filterResult(
            observations, isLandscape: isLandscape, modelCards: modelCards)
        let filtered = filterResult.observations
        if filtered.isEmpty, filterResult.needsCardModel {
            // Nothing is left to validate, but the model's next look can change that.
            _ = scanYOLOBoxes(pixelBuffer: pixelBuffer, timestamp: timestamp)
        }
        let validationResult = validateScanObservations(
            filtered,
            pixelBuffer: pixelBuffer,
            timestamp: timestamp
        )

        #if DEBUG
        logScanFrame(
            observations: observations,
            filterResult: filterResult,
            validationResult: validationResult
        )
        #endif

        return validationResult.observations.compactMap { observation in
            finds.first { $0.observation === observation }.map {
                DetectedCard(from: observation, timestamp: $0.seenAt)
            }
        }
    }

    // MARK: - Auto Scan YOLO Detection

    /// Detects cards using the bundled YOLO model for Auto Scan mode.
    ///
    /// Converts YOLO top-left-origin boxes to Vision bottom-left-origin coordinates
    /// so the existing overlay renderer can draw them without modification.
    private func detectAutoScanCard(
        pixelBuffer: CVPixelBuffer,
        timestamp: TimeInterval
    ) -> [DetectedCard] {
        guard let boxes = runYOLODetection(in: pixelBuffer) else { return [] }
        return boxes.map { box in
            // Flip Y: Vision uses bottom-left origin; YOLO uses top-left origin.
            let visionBox = CGRect(
                x: box.rect.minX,
                y: 1.0 - box.rect.maxY,
                width: box.rect.width,
                height: box.rect.height
            )
            return DetectedCard(
                boundingBox: visionBox,
                topLeft: CGPoint(x: visionBox.minX, y: visionBox.maxY),
                topRight: CGPoint(x: visionBox.maxX, y: visionBox.maxY),
                bottomRight: CGPoint(x: visionBox.maxX, y: visionBox.minY),
                bottomLeft: CGPoint(x: visionBox.minX, y: visionBox.minY),
                confidence: box.confidence,
                timestamp: timestamp
            )
        }
    }
}

// MARK: - YOLO validation helpers

private extension CardDetectionEngine {
    func validateScanObservations(
        _ observations: [VNRectangleObservation],
        pixelBuffer: CVPixelBuffer,
        timestamp: TimeInterval
    ) -> ScanYOLOValidationResult {
        guard !observations.isEmpty else {
            return ScanYOLOValidationResult(
                observations: [], yoloBoxes: [], yoloAcceptedCount: 0, yoloRejectedCount: 0, usedFallback: false
            )
        }
        let yoloBoxes = scanYOLOBoxes(pixelBuffer: pixelBuffer, timestamp: timestamp)
        let validation = ScanYOLOSupport.validate(observations, with: yoloBoxes)
        return ScanYOLOValidationResult(
            observations: validation.observations,
            yoloBoxes: yoloBoxes ?? [],
            yoloAcceptedCount: validation.yoloAcceptedCount,
            yoloRejectedCount: validation.yoloRejectedCount,
            usedFallback: validation.usedFallback
        )
    }

    func scanYOLOBoxes(pixelBuffer: CVPixelBuffer, timestamp: TimeInterval) -> [CGRect]? {
        let decision = scanYOLOValidationState.boxesForFrame(timestamp: timestamp)
        if decision.shouldStartRefresh {
            refreshScanYOLOBoxes(pixelBuffer: pixelBuffer, timestamp: timestamp, generation: decision.generation)
        }
        return decision.cachedBoxes
    }

    func runYOLODetection(in pixelBuffer: CVPixelBuffer) -> [CardBoundingBox]? {
        guard let detector = yoloDetector else { return nil }
        return yoloQueue.sync { detector.detect(in: pixelBuffer) }
    }

    func refreshScanYOLOBoxes(pixelBuffer: CVPixelBuffer, timestamp: TimeInterval, generation: Int) {
        guard let detector = yoloDetector else {
            scanYOLOValidationState.finishRefreshWithoutResult()
            return
        }
        let sendableDetector = SendableYOLODetector(detector: detector)
        let sendablePixelBuffer = SendablePixelBuffer(buffer: pixelBuffer)
        yoloQueue.async { [weak self] in
            #if DEBUG
            let start = ContinuousClock.now
            #endif
            let boxes = sendableDetector.detector.detect(in: sendablePixelBuffer.buffer)
                .map { ScanYOLOSupport.visionBox(from: $0.rect) }
            #if DEBUG
            self?.timings.record(.model, since: start)
            #endif
            self?.visionQueue.async { [weak self] in
                guard let self else { return }
                self.scanYOLOValidationState.storeRefresh(boxes: boxes, timestamp: timestamp, generation: generation)
            }
        }
    }
}

// MARK: - DetectedCard convenience init from VNRectangleObservation

private extension DetectedCard {
    init(from obs: VNRectangleObservation, timestamp: TimeInterval) {
        self.init(
            boundingBox: obs.boundingBox,
            topLeft: obs.topLeft,
            topRight: obs.topRight,
            bottomRight: obs.bottomRight,
            bottomLeft: obs.bottomLeft,
            confidence: obs.confidence,
            timestamp: timestamp
        )
    }
}

private struct SendablePixelBuffer: @unchecked Sendable {
    let buffer: CVPixelBuffer
}

private struct SendableYOLODetector: @unchecked Sendable {
    let detector: YOLOCardDetector
}

// MARK: - Debug logging

#if DEBUG
extension CardDetectionEngine {
    func logScanFrame(
        observations: [VNRectangleObservation],
        filterResult: RectangleFilter.FilterResult,
        validationResult: ScanYOLOValidationResult
    ) {
        debugScanFrameCount += 1
        guard debugScanFrameCount % 30 == 1 else { return }
        let minAR = RectangleFilter.visionMinAspectRatio
        let maxAR = RectangleFilter.visionMaxAspectRatio
        let filtered = filterResult.observations
        print("[RectDetect] bounds=[\(minAR), \(maxAR)]"
              + " raw=\(observations.count)"
              + " filtered=\(filtered.count)"
              + " final=\(validationResult.observations.count)")
        if filterResult.containmentSuppressionCount > 0 {
            print("[RectDetect]   suppressed nested=\(filterResult.containmentSuppressionCount)")
        }
        if validationResult.usedFallback {
            print("[RectDetect]   YOLO validation unavailable; using rectangle-only fallback")
        } else if validationResult.yoloRejectedCount > 0 || validationResult.yoloAcceptedCount > 0 {
            print("[RectDetect]   YOLO accepted=\(validationResult.yoloAcceptedCount)"
                  + " rejected=\(validationResult.yoloRejectedCount)"
                  + " boxes=\(validationResult.yoloBoxes.count)")
        }
        for (i, obs) in observations.enumerated() {
            logObservation(obs, index: i)
        }
    }

    private func logObservation(_ obs: VNRectangleObservation, index i: Int) {
        let box = obs.boundingBox
        let topEdge = hypot(obs.topRight.x - obs.topLeft.x, obs.topRight.y - obs.topLeft.y)
        let bottomEdge = hypot(obs.bottomRight.x - obs.bottomLeft.x, obs.bottomRight.y - obs.bottomLeft.y)
        let leftEdge = hypot(obs.bottomLeft.x - obs.topLeft.x, obs.bottomLeft.y - obs.topLeft.y)
        let rightEdge = hypot(obs.bottomRight.x - obs.topRight.x, obs.bottomRight.y - obs.topRight.y)
        let d1 = hypot(obs.topRight.x - obs.bottomLeft.x, obs.topRight.y - obs.bottomLeft.y)
        let d2 = hypot(obs.topLeft.x - obs.bottomRight.x, obs.topLeft.y - obs.bottomRight.y)
        let confStr = String(format: "%.2f", obs.confidence)
        let boxStr = String(format: "%.3f,%.3f %.3fx%.3f", box.minX, box.minY, box.width, box.height)
        print("[RectDetect]   [\(i)] conf=\(confStr) box=\(boxStr)")
        let tlStr = String(format: "%.3f,%.3f", obs.topLeft.x, obs.topLeft.y)
        let trStr = String(format: "%.3f,%.3f", obs.topRight.x, obs.topRight.y)
        let brStr = String(format: "%.3f,%.3f", obs.bottomRight.x, obs.bottomRight.y)
        let blStr = String(format: "%.3f,%.3f", obs.bottomLeft.x, obs.bottomLeft.y)
        print("[RectDetect]     corners: tl=\(tlStr) tr=\(trStr) br=\(brStr) bl=\(blStr)")
        let edgeStrs = [topEdge, bottomEdge, leftEdge, rightEdge].map { String(format: "%.3f", $0) }
        let diagStr = String(format: "%.3f,%.3f", d1, d2)
        print("[RectDetect]     edges: top=\(edgeStrs[0]) bot=\(edgeStrs[1])"
              + " left=\(edgeStrs[2]) right=\(edgeStrs[3]) diag=\(diagStr)")
    }

    func scanYOLOValidationStateSnapshot() -> ScanYOLOValidationState {
        syncOnVisionQueue { scanYOLOValidationState }
    }

    func setScanYOLOValidationStateForTesting(_ state: ScanYOLOValidationState) {
        syncOnVisionQueue { scanYOLOValidationState = state }
    }

    func storeScanYOLORefreshForTesting(boxes: [CGRect], timestamp: TimeInterval, generation: Int) {
        syncOnVisionQueue {
            scanYOLOValidationState.storeRefresh(boxes: boxes, timestamp: timestamp, generation: generation)
        }
    }

    func validateScanObservationsForTesting(
        _ observations: [VNRectangleObservation],
        pixelBuffer: CVPixelBuffer,
        timestamp: TimeInterval
    ) -> ScanYOLOValidationResult {
        syncOnVisionQueue {
            validateScanObservations(observations, pixelBuffer: pixelBuffer, timestamp: timestamp)
        }
    }
}
#endif
