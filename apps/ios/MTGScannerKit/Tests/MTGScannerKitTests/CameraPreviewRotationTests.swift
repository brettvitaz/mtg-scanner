import AVFoundation
import UIKit
import XCTest
@testable import MTGScannerKit

@MainActor
final class CameraPreviewRotationTests: XCTestCase {
    func testPreviewUsesTheCameraAngleAndFollowsUnfolding() {
        let camera = FakeCameraAngle(90)
        let controller = makeController(camera)
        show(controller, size: CGSize(width: 402, height: 874))
        XCTAssertEqual(controller.previewAngle, 90)
        // Unfolding makes the screen wider than tall, but the camera itself has not turned.
        controller.view.frame = CGRect(x: 0, y: 0, width: 900, height: 700)
        controller.viewDidLayoutSubviews()
        XCTAssertEqual(controller.previewAngle, 90)
        camera.angle = 180
        XCTAssertEqual(controller.previewAngle, 180)
        controller.shutDown()
    }

    func testOutgoingPreviewIgnoresLaterCameraTurns() {
        let camera = FakeCameraAngle(90)
        let controller = makeController(camera)
        show(controller, size: CGSize(width: 402, height: 874))
        controller.viewWillDisappear(false)
        camera.angle = 0
        XCTAssertEqual(controller.previewAngle, 90)
        controller.shutDown()
    }

    func testOnlyQuarterTurnedPreviewsShowTheSensorUpright() {
        XCTAssertFalse(CameraViewController.isSensorLevel(atPreviewAngle: 90))
        XCTAssertFalse(CameraViewController.isSensorLevel(atPreviewAngle: 270))
        XCTAssertTrue(CameraViewController.isSensorLevel(atPreviewAngle: 0))
        XCTAssertTrue(CameraViewController.isSensorLevel(atPreviewAngle: 180))
    }

    func testTablePhotoMatchesThePreviewAndStationPhotoStaysFixedToThePhone() {
        XCTAssertEqual(CameraSessionManager.photoAngle(matching: 180, mountedAngle: 90), 180)
        XCTAssertEqual(CameraSessionManager.photoAngle(matching: nil, mountedAngle: 90), 90)
    }

    private func makeController(_ camera: FakeCameraAngle) -> CameraViewController {
        let controller = CameraViewController(startSession: { $0() })
        controller.makePreviewAngleSource = { _ in camera }
        return controller
    }

    private func show(_ controller: CameraViewController, size: CGSize) {
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(origin: .zero, size: size)
        controller.viewWillAppear(false)
        controller.viewDidAppear(false)
        controller.viewDidLayoutSubviews()
    }
}

private final class FakeCameraAngle: NSObject, PreviewAngleSource {
    @objc dynamic var angle: CGFloat

    init(_ angle: CGFloat) { self.angle = angle }

    var previewAngle: CGFloat { angle }

    func observePreviewAngle(_ handler: @escaping @MainActor (CGFloat) -> Void) -> NSKeyValueObservation {
        observe(\.angle, options: [.new]) { _, change in
            guard let angle = change.newValue else { return }
            MainActor.assumeIsolated { handler(angle) }
        }
    }
}
