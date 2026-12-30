import AVFoundation
import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import MTGScannerKit

@MainActor
final class StationSceneLifecycleTests: XCTestCase {
    // Removing the root's Station suspension must request an unavailable photo at the old deadline.
    func testInactivityCancelsSettlementBeforeTheStoppedCameraIsRequested() async throws {
        let model = AutoScanViewModel(detector: nil)
        let photo = expectation(description: "Inactive settlement must not request a photo")
        photo.isInverted = true
        model.captureFocusedPhoto = { _ in
            photo.fulfill()
            return .failure(.unavailable)
        }
        let host = try SceneCaptureHost(model: model)
        defer { closeScanCountWindow(host.window) }
        try await host.waitUntilConfigured()
        model.captureDelay = 0.15
        model.start()
        let oldSession = model.scanSessionID
        model.presenceTracker.onNewCardSignal?(host.box, oldSession)
        try await waitForScanCount { model.captureState == .settling }
        host.phase.value = .inactive
        await fulfillment(of: [photo], timeout: 0.4)
        XCTAssertNil(model.captureFailure)
        XCTAssertTrue(model.isActive)
        XCTAssertEqual(model.stationStatus, .paused)
        XCTAssertFalse(model.canCaptureManually)
        XCTAssertFalse(model.canChangeZoom)
        host.phase.value = .active
        try await waitForScanCount { model.stationStatus == .preparing }
        model.presenceTracker.onReadinessChanged?(true, oldSession)
        XCTAssertEqual(model.stationStatus, .preparing)
        model.stop()
    }

    // Keeping the pre-interruption reference would report Ready without learning the returned scene.
    func testForegroundReadinessRequiresFreshSamplesAndRejectsStaleCallbacks() async throws {
        let model = AutoScanViewModel(detector: nil)
        let host = try SceneCaptureHost(model: model)
        defer { closeScanCountWindow(host.window) }
        try await host.waitUntilConfigured()
        model.start()
        try await learnReference(model)
        let oldSession = model.scanSessionID
        host.phase.value = .inactive
        try await waitForScanCount { model.stationStatus == .paused }
        host.phase.value = .background
        model.presenceTracker.onReadinessChanged?(true, oldSession)
        XCTAssertEqual(model.stationStatus, .paused)
        host.phase.value = .active
        try await waitForScanCount { model.stationStatus == .preparing }
        XCTAssertNotEqual(model.scanSessionID, oldSession)
        try await learnReference(model)
        model.stop()
    }

    // Cancelling accepted work or its preserved generation must lose the pending recognition here.
    func testAcceptedPhotoAndCropSurviveRepeatedSceneInterruptions() async throws {
        for suspendPhoto in [true, false] {
            let gate = SceneWorkGate()
            let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }
            let box = CGRect(x: 0.25, y: 0.2, width: 0.3, height: 0.6)
            let queue = RecognitionQueue()
            queue.maxConcurrent = 0
            let model = AutoScanViewModel(
                detectorProvider: { nil }, recognitionQueue: queue,
                capturePhoto: {
                    if suspendPhoto { await gate.run() }
                    return .cameraCapture(image: image, data: Data([1]))
                }, detectBox: { _ in box }, cropImage: { _, _ in
                    if !suspendPhoto { await gate.run() }
                    return CardCropResult(crops: [image], detectedCount: 1)
                }
            )
            let host = try SceneCaptureHost(model: model)
            defer { closeScanCountWindow(host.window) }
            try await host.waitUntilConfigured()
            queue.maxConcurrent = 0
            model.start()
            model.captureManually()
            try await waitForGate(gate)
            try await interruptCapture(host)
            await gate.finish()
            try await waitForScanCount { queue.pendingCount == 1 }
            XCTAssertFalse(model.canCaptureManually)
            // The card is queued just before its capture is released, so Paused can follow a moment later.
            try await waitForScanCount { model.stationStatus == .paused }
            host.phase.value = .active
            try await waitForScanCount { queue.pendingCount == 1 && model.canCaptureManually }
            XCTAssertNil(model.captureFailure)
            XCTAssertFalse(model.isCalibrated)
            XCTAssertEqual(model.stationStatus, .preparing)
            try await learnReference(model)
            model.stop()
        }
    }

    // Foregrounding must not undo an explicit Stop or a navigation stop while suspended.
    func testStopAndNavigationDuringSuspensionDoNotRestartStation() async throws {
        for navigate in [false, true] {
            let model = AutoScanViewModel(detector: nil)
            let host = try SceneCaptureHost(model: model)
            defer { closeScanCountWindow(host.window) }
            try await host.waitUntilConfigured()
            model.start()
            host.phase.value = .inactive
            try await waitForScanCount { model.stationStatus == .paused }
            if navigate { host.app.selectTab(.results) } else { model.stop() }
            try await waitForScanCount { !model.isActive }
            host.phase.value = .active
            try await waitForScanCount { model.stationStatus == .stopped }
            XCTAssertFalse(model.isActive)
        }
    }

    private func interruptCapture(_ host: SceneCaptureHost) async throws {
        for phase in [ScenePhase.inactive, .active, .background] {
            let previous = host.model.scanSessionID
            host.phase.value = phase
            try await waitForScanCount { host.model.scanSessionID != previous }
            XCTAssertFalse(host.model.canCaptureManually)
        }
    }

    private func waitForGate(_ gate: SceneWorkGate) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            if await gate.waiting { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Accepted capture did not reach its work gate")
    }

    private func learnReference(_ model: AutoScanViewModel) async throws {
        for _ in 0..<7 {
            model.processFrame(try sceneFrame())
            await model.presenceTracker.finishRearming()
        }
        XCTAssertEqual(model.stationStatus, .preparing)
        model.processFrame(try sceneFrame())
        await model.presenceTracker.finishRearming()
        try await waitForScanCount { model.stationStatus == .ready }
    }

    private func sceneFrame() throws -> CMSampleBuffer {
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 64, 64, kCVPixelFormatType_32BGRA,
                                          nil, &buffer), kCVReturnSuccess)
        let pixels = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(pixels, [])
        memset(try XCTUnwrap(CVPixelBufferGetBaseAddress(pixels)), 128, CVPixelBufferGetBytesPerRow(pixels) * 64)
        CVPixelBufferUnlockBaseAddress(pixels, [])
        var format: CMVideoFormatDescription?
        XCTAssertEqual(CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
                       imageBuffer: pixels, formatDescriptionOut: &format), noErr)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault, imageBuffer: pixels,
            formatDescription: try XCTUnwrap(format), sampleTiming: &timing, sampleBufferOut: &sample), noErr)
        return try XCTUnwrap(sample)
    }
}

@MainActor
@Observable
private final class CaptureScenePhase { var value = ScenePhase.active }

@MainActor
private final class SceneCaptureHost {
    /// Kept past each test, because the root view's feedback retry may still run after the test ends.
    private static var containers = [ModelContainer]()

    let app = AppModel()
    let phase = CaptureScenePhase()
    let model: AutoScanViewModel
    let window: UIWindow
    let box = CGRect(x: 0.25, y: 0.2, width: 0.3, height: 0.6)

    init(model: AutoScanViewModel) throws {
        self.model = model
        app.selectTab(.station)
        let context = try makeScanCountContext()
        Self.containers.append(context.container)
        let session = CameraSessionManager()
        let phase = phase
        let root = SceneCaptureRoot(app: app, phase: phase, session: session, model: model)
            .modelContainer(context.container)
        window = makeScanCountWindow(view: root)
    }

    func waitUntilConfigured() async throws {
        try await waitForScanCount { self.model.appModel != nil }
    }
}

private actor SceneWorkGate {
    private var continuation: CheckedContinuation<Void, Never>?
    var waiting: Bool { continuation != nil }
    func run() async { await withCheckedContinuation { continuation = $0 } }
    func finish() { continuation?.resume(); continuation = nil }
}

private struct SceneCaptureRoot: View {
    let app: AppModel
    let phase: CaptureScenePhase
    let session: CameraSessionManager
    let model: AutoScanViewModel
    @State private var library = LibraryViewModel()

    var body: some View {
        RootTabView(cameraSession: session, captureModel: model) { mode, active in
            AnyView(ScanView(detectionMode: .constant(mode), isActive: active,
                             autoScanViewModel: model, previewContent: { _ in AnyView(Color.black) },
                             cameraSession: session))
        }
        .environment(app).environment(library).environment(\.scenePhase, phase.value)
    }
}
