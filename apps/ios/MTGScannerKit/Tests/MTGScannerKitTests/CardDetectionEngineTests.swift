import XCTest
import CoreVideo
import Vision
@testable import MTGScannerKit

final class CardDetectionEngineTests: XCTestCase {

    func testUpdateDetectionModeResetsScanYoloValidationState() {
        let engine = CardDetectionEngine()
        let initial = engine.scanYOLOValidationStateSnapshot()

        engine.updateDetectionMode(.auto)

        let updated = engine.scanYOLOValidationStateSnapshot()
        XCTAssertEqual(updated.generation, initial.generation + 1)
        XCTAssertEqual(updated.boxes, [])
        XCTAssertNil(updated.lastTimestamp)
        XCTAssertFalse(updated.hasCachedBoxes)
    }

    func testUpdateIsLandscapeResetsScanYoloValidationState() {
        let engine = CardDetectionEngine()
        let initial = engine.scanYOLOValidationStateSnapshot()

        engine.updateIsLandscape(true)

        let updated = engine.scanYOLOValidationStateSnapshot()
        XCTAssertEqual(updated.generation, initial.generation + 1)
        XCTAssertEqual(updated.boxes, [])
        XCTAssertNil(updated.lastTimestamp)
        XCTAssertFalse(updated.hasCachedBoxes)
    }

    func testValidateScanObservationsSkipsYOLOStateChangesWhenNoRectanglesRemain() throws {
        let engine = CardDetectionEngine()
        let initial = engine.scanYOLOValidationStateSnapshot()
        let pixelBuffer = try makePixelBuffer()

        let result = engine.validateScanObservationsForTesting([], pixelBuffer: pixelBuffer, timestamp: 1.0)

        let updated = engine.scanYOLOValidationStateSnapshot()
        XCTAssertEqual(result.observations.count, 0)
        XCTAssertEqual(result.yoloBoxes, [])
        XCTAssertEqual(result.yoloAcceptedCount, 0)
        XCTAssertEqual(result.yoloRejectedCount, 0)
        XCTAssertFalse(result.usedFallback)
        XCTAssertEqual(updated.frameCounter, initial.frameCounter)
        XCTAssertFalse(updated.refreshInFlight)
        XCTAssertEqual(updated.generation, initial.generation)
    }

    func testUpdateDetectionModeClearsCachedYOLOBoxesBeforeNextValidation() throws {
        let engine = CardDetectionEngine()
        var state = CardDetectionEngine.ScanYOLOValidationState()
        let cachedBoxes = [CGRect(x: 0.10, y: 0.10, width: 0.20, height: 0.30)]
        state.storeRefresh(boxes: cachedBoxes, timestamp: 1.0, generation: state.generation)
        engine.setScanYOLOValidationStateForTesting(state)

        engine.updateDetectionMode(.auto)
        let result = engine.validateScanObservationsForTesting(
            [makeObservation(box: cachedBoxes[0], confidence: 0.9)],
            pixelBuffer: try makePixelBuffer(),
            timestamp: 1.1
        )

        XCTAssertTrue(result.usedFallback)
        XCTAssertEqual(result.yoloBoxes, [])
        XCTAssertEqual(engine.scanYOLOValidationStateSnapshot().boxes, [])
    }

    func testUpdateIsLandscapeClearsCachedYOLOBoxesBeforeNextValidation() throws {
        let engine = CardDetectionEngine()
        var state = CardDetectionEngine.ScanYOLOValidationState()
        let cachedBoxes = [CGRect(x: 0.12, y: 0.14, width: 0.18, height: 0.28)]
        state.storeRefresh(boxes: cachedBoxes, timestamp: 1.0, generation: state.generation)
        engine.setScanYOLOValidationStateForTesting(state)

        engine.updateIsLandscape(true)
        let result = engine.validateScanObservationsForTesting(
            [makeObservation(box: cachedBoxes[0], confidence: 0.9)],
            pixelBuffer: try makePixelBuffer(),
            timestamp: 1.1
        )

        XCTAssertTrue(result.usedFallback)
        XCTAssertEqual(result.yoloBoxes, [])
        XCTAssertEqual(engine.scanYOLOValidationStateSnapshot().boxes, [])
    }

    func testStoreRefreshFromStaleGenerationIsIgnoredAfterModeChange() {
        let engine = CardDetectionEngine()
        let staleGeneration = engine.scanYOLOValidationStateSnapshot().generation

        engine.updateDetectionMode(.auto)
        engine.storeScanYOLORefreshForTesting(
            boxes: [CGRect(x: 0.15, y: 0.15, width: 0.22, height: 0.32)],
            timestamp: 1.2,
            generation: staleGeneration
        )

        let updated = engine.scanYOLOValidationStateSnapshot()
        XCTAssertEqual(updated.boxes, [])
        XCTAssertNil(updated.lastTimestamp)
        XCTAssertFalse(updated.hasCachedBoxes)
        XCTAssertEqual(updated.generation, staleGeneration + 1)
    }

    func testChangingModeForgetsTheCardsSeenBefore() throws {
        let engine = CardDetectionEngine()
        let feed = FrameFeed(engine: engine)
        let cards = try LiveFrame.make(showing: [CGRect(x: 610, y: 290, width: 700, height: 500)])
        let empty = try LiveFrame.make(showing: [])
        for _ in 0..<12 { _ = try feed.outlines(of: cards) }
        XCTAssertEqual(try feed.outlines(of: empty).count, 1, "One missed frame must not hide a card")

        engine.updateDetectionMode(.auto)
        engine.updateDetectionMode(.scan)

        XCTAssertEqual(try feed.outlines(of: empty).count, 0)
    }

    func testStationFramesAreNotSearched() throws {
        let engine = CardDetectionEngine()
        let frame = try LiveFrame.make(showing: [CGRect(x: 610, y: 290, width: 700, height: 500)])
        var searched = 0
        engine.onDetection = { _ in searched += 1 }

        engine.updateDetectionMode(.auto)
        for index in 0..<5 {
            engine.process(frame, timestamp: Double(index) / 30)
            _ = engine.currentDetectionMode // Waits for the frame in progress.
        }
        RunLoop.main.run(until: Date() + 0.2)
        XCTAssertEqual(searched, 0)

        engine.updateDetectionMode(.scan)
        XCTAssertNoThrow(try FrameFeed(engine: engine).outlines(of: frame), "Table must still search afterwards")
    }

    func testFramesThatArriveDuringWorkAreSkipped() throws {
        let engine = CardDetectionEngine()
        let frame = try LiveFrame.make(showing: [])
        var processed = 0
        engine.onDetection = { _ in processed += 1 }

        for index in 0..<50 { engine.process(frame, timestamp: Double(index) / 30) }
        _ = engine.currentDetectionMode // Waits for the frame in progress.
        RunLoop.main.run(until: Date() + 0.2)

        XCTAssertGreaterThan(processed, 0)
        XCTAssertLessThan(processed, 10)
        XCTAssertNoThrow(try FrameFeed(engine: engine).outlines(of: frame), "Later frames must still get through")
    }

    func testFrameTimesAreSummedUpEveryThirtyFrames() {
        let timings = FrameTimings()
        timings.recordSkippedFrame()
        for time in 1..<FrameTimings.framesPerSummary { timings.record(.frame, milliseconds: Double(time)) }
        XCTAssertNil(timings.nextSummary())

        timings.record(.frame, milliseconds: 90)

        XCTAssertEqual(timings.nextSummary(), "[FrameTime] ms typical/slowest frame=16.0/90.0 skipped=1")
        XCTAssertNil(timings.nextSummary())
    }

    private func makePixelBuffer() throws -> CVPixelBuffer {
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            8,
            8,
            kCVPixelFormatType_32BGRA,
            nil,
            &pixelBuffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)
        return try XCTUnwrap(pixelBuffer)
    }

    private func makeObservation(box: CGRect, confidence: Float) -> VNRectangleObservation {
        let observation = VNRectangleObservation()
        observation.setValue(box, forKey: "boundingBox")
        observation.setValue(confidence, forKey: "confidence")
        observation.setValue(CGPoint(x: box.minX, y: box.maxY), forKey: "topLeft")
        observation.setValue(CGPoint(x: box.maxX, y: box.maxY), forKey: "topRight")
        observation.setValue(CGPoint(x: box.maxX, y: box.minY), forKey: "bottomRight")
        observation.setValue(CGPoint(x: box.minX, y: box.minY), forKey: "bottomLeft")
        return observation
    }
}
