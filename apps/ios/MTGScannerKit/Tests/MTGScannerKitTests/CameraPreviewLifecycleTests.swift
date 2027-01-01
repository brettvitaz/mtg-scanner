import AVFoundation
import UIKit
import XCTest
@testable import MTGScannerKit

@MainActor
final class CameraPreviewLifecycleTests: XCTestCase {
    // Loading another tab must not replace the displayed preview or resize it offscreen.
    func testModeHandoffReusesTheConnectedPreviewAndIgnoresOutgoingLayout() throws {
        let manager = CameraSessionManager()
        let table = CameraViewController(sessionManager: manager, startSession: { $0() })
        let station = CameraViewController(sessionManager: manager, startSession: { $0() })
        table.loadViewIfNeeded()
        table.view.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        table.viewWillAppear(false)
        table.viewDidLayoutSubviews()
        let preview = try XCTUnwrap(table.view.layer.sublayers?.compactMap { $0 as? AVCaptureVideoPreviewLayer }.first)
        station.loadViewIfNeeded()
        XCTAssertTrue(preview.superlayer === table.view.layer, "Preloading must not steal the live preview")
        station.view.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
        station.viewWillAppear(false)
        station.viewDidLayoutSubviews()
        XCTAssertTrue(preview.superlayer === station.view.layer)
        table.viewDidLayoutSubviews()
        XCTAssertEqual(preview.frame.size, CGSize(width: 375, height: 667))
        table.viewWillAppear(false)
        XCTAssertTrue(preview.superlayer === table.view.layer)
        XCTAssertEqual(preview.frame.size, CGSize(width: 402, height: 874))
        table.shutDown()
        station.shutDown()
    }

    func testCaptureTabHandoffDoesNotStopAndRestartTheRunningSession() {
        let session = LifecycleCaptureSession()
        let manager = CameraSessionManager(session: session)
        manager.setCaptureVisible(true)
        let table = UUID()
        let station = UUID()
        manager.setFrameHandler(owner: table) { _ in }
        manager.start(owner: table, onStarted: {})
        manager.pauseForNavigation(owner: table)
        manager.setFrameHandler(owner: station) { _ in }
        manager.start(owner: station, onStarted: {})
        manager.sessionQueue.sync {
            XCTAssertEqual(session.starts, 1)
            XCTAssertEqual(session.stops, 0)
        }
        manager.setCaptureVisible(false)
        manager.sessionQueue.sync { XCTAssertEqual(session.stops, 1) }
    }

    func testLeavingCaptureWhileALensChangeWaitsForAPhotoKeepsTheCameraOff() {
        for leaves in [true, false] {
            let session = LifecycleCaptureSession()
            let manager = CameraSessionManager(session: session)
            manager.setCaptureVisible(true)
            manager.setFrameHandler(owner: UUID()) { _ in }
            manager.configure(camera: .standard)
            manager.sessionQueue.sync {
                manager.isSessionReady = true
                manager.suppressCaptureForTesting = true
            }
            manager.captureFocusedPhoto(focusPoint: nil) { _ in }
            let station = UUID()
            manager.configure(camera: .automatic)
            manager.setFrameHandler(owner: station) { _ in }
            let started = expectation(description: "The start still reports back")
            manager.start(owner: station) { started.fulfill() }
            if leaves { manager.setCaptureVisible(false) }
            manager.sessionQueue.sync {
                XCTAssertFalse(session.isRunning, "The start waits for the photo")
                manager.finishCaptureForTesting(handler: manager.activeHandlerForTesting())
                XCTAssertEqual(session.isRunning, !leaves)
            }
            wait(for: [started], timeout: 2)
        }
    }

    // The simulator has no camera, so opening a lens fails here as it rarely does on a phone.
    func testALensThatCannotBeOpenedIsReportedOnlyOnceALaterTryWorks() {
        let session = LifecycleCaptureSession()
        let manager = CameraSessionManager(session: session)
        let oldOutput = AVCaptureVideoDataOutput()
        XCTAssertTrue(session.canAddOutput(oldOutput))
        session.addOutput(oldOutput)
        manager.setCaptureVisible(true)
        let table = UUID()
        manager.configure(camera: .standard)
        manager.setFrameHandler(owner: table) { _ in }
        let started = expectation(description: "The lens runs")
        nonisolated(unsafe) var isReported = false
        manager.start(owner: table) { isReported = true; started.fulfill() }
        manager.sessionQueue.sync {
            XCTAssertTrue(session.outputs.isEmpty, "The other mode's lens must not stay")
            XCTAssertFalse(manager.isSessionReady)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertFalse(isReported)

        manager.setCaptureVisible(false)
        manager.sessionQueue.sync { manager.suppressCaptureForTesting = true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertFalse(isReported)
        manager.setCaptureVisible(true)

        wait(for: [started], timeout: 2)
        manager.sessionQueue.sync { XCTAssertTrue(manager.isSessionReady) }
    }

    // A lens change that waits for the photo takes a moment. The photo must not wait for it in turn.
    func testAPhotoIsHandedOverBeforeTheWorkThatWaitedForIt() {
        let handedOver = DispatchSemaphore(value: 0)
        let finished = expectation(description: "The waiting work ran")
        let handler = PhotoCaptureHandler(
            generation: 1, maxPhotoDimensions: CMVideoDimensions(width: 0, height: 0),
            completion: { _ in handedOver.signal() }, sessionQueue: DispatchQueue(label: "test"),
            onDone: { _ in
                XCTAssertEqual(handedOver.wait(timeout: .now() + 2), .success)
                finished.fulfill()
            }
        )
        DispatchQueue.global().async { handler.cancel() }
        wait(for: [finished], timeout: 4)
    }

    func testCaptureWaitsUntilTheLensRunsWithItsZoom() async throws {
        let model = AutoScanViewModel(detector: nil)
        var finishStart: (@MainActor @Sendable () -> Void)?
        let camera = CameraViewController(startSession: { finishStart = $0 })
        camera.onCameraReadyChanged = { model.isCameraStarting = !$0 }
        camera.loadViewIfNeeded()

        camera.viewDidAppear(false)
        XCTAssertFalse(model.canCaptureManually)
        model.start()
        XCTAssertFalse(model.isActive)

        try XCTUnwrap(finishStart)()
        try await waitForScanCount { model.canCaptureManually }
        model.start()
        XCTAssertTrue(model.isActive)
        model.stop()
        camera.shutDown()
    }

    // Reopening the app can ask for the camera before iOS gives it back. The picture then returns by itself.
    func testCameraReturnedLateAfterReopeningAcceptsPhotos() {
        let session = LifecycleCaptureSession()
        let manager = makeVisibleManager(session)
        manager.sessionQueue.sync { XCTAssertTrue(manager.isSessionReady) }
        manager.setCaptureVisible(false)
        manager.sessionQueue.sync { session.interrupt() }
        manager.setCaptureVisible(true)
        manager.start(owner: nil, onStarted: {})
        manager.sessionQueue.sync { XCTAssertFalse(manager.isSessionReady) }
        manager.sessionQueue.sync { session.endInterruption() }
        manager.sessionQueue.sync { XCTAssertTrue(manager.isSessionReady) }
    }

    func testInterruptedCameraRefusesPhotosUntilItReturns() {
        let session = LifecycleCaptureSession()
        let manager = makeVisibleManager(session)
        manager.sessionQueue.sync { session.interrupt() }
        manager.sessionQueue.sync { XCTAssertFalse(manager.isSessionReady) }
        manager.sessionQueue.sync { session.endInterruption() }
        manager.sessionQueue.sync { XCTAssertTrue(manager.isSessionReady) }
    }

    // A camera that comes back while its screen is paused must not accept photos for that screen.
    func testCameraReturnedWhilePausedStaysUnavailable() {
        let session = LifecycleCaptureSession()
        let manager = makeVisibleManager(session)
        manager.sessionQueue.sync { session.interrupt() }
        manager.pauseForNavigation()
        manager.sessionQueue.sync { session.endInterruption() }
        manager.sessionQueue.sync {
            XCTAssertTrue(session.isRunning)
            XCTAssertFalse(manager.isSessionReady)
        }
    }

    // iOS keeps a start request while it withholds the camera. Leaving must cancel it, or the camera turns on later.
    func testLeavingWhileTheCameraIsWithheldKeepsItOff() {
        let session = LifecycleCaptureSession()
        let manager = makeVisibleManager(session)
        manager.sessionQueue.sync { session.interrupt() }
        manager.setCaptureVisible(false)
        manager.sessionQueue.sync { session.endInterruption() }
        manager.sessionQueue.sync { XCTAssertFalse(session.isRunning) }
        manager.setCaptureVisible(true)
        manager.start(owner: nil, onStarted: {})
        manager.sessionQueue.sync { XCTAssertTrue(manager.isSessionReady) }
    }

    func testCameraLostWhileWaitingForFocusFailsThePhoto() async throws {
        let session = LifecycleCaptureSession()
        let manager = makeVisibleManager(session)
        let failed = expectation(description: "The photo failed")
        manager.captureFocusedPhoto(focusPoint: nil) { result in
            if case .failure(.unavailable) = result { failed.fulfill() }
        }
        try manager.sessionQueue.sync {
            let handler = try XCTUnwrap(manager.activeHandlerForTesting() as? PhotoCaptureHandler)
            session.interrupt()
            manager.issueCapture(handler: handler)
            XCTAssertFalse(manager.isCaptureInFlightForTesting())
        }
        await fulfillment(of: [failed], timeout: 1)
    }

    private func makeVisibleManager(_ session: LifecycleCaptureSession) -> CameraSessionManager {
        let manager = CameraSessionManager(session: session)
        manager.sessionQueue.sync { manager.suppressCaptureForTesting = true }
        manager.setCaptureVisible(true)
        manager.start(owner: nil, onStarted: {})
        return manager
    }
}

final class LifecycleCaptureSession: AVCaptureSession, @unchecked Sendable {
    var starts = 0
    var stops = 0
    private var wantsRunning = false
    private var heldBySystem = false
    override var isRunning: Bool { wantsRunning && !heldBySystem }
    override func startRunning() { starts += 1; change { wantsRunning = true } }
    override func stopRunning() { stops += 1; change { wantsRunning = false } }
    func interrupt() { change { heldBySystem = true } }
    func endInterruption() { change { heldBySystem = false } }

    private func change(_ update: () -> Void) {
        willChangeValue(for: \.isRunning)
        update()
        didChangeValue(for: \.isRunning)
    }
}
