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

private final class LifecycleCaptureSession: AVCaptureSession, @unchecked Sendable {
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
