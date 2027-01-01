import AVFoundation
import XCTest
@testable import MTGScannerKit

final class AutoScanCameraTests: XCTestCase {
    func testAutoScanAutomaticallyUsesCloseUpWhenCapable() {
        XCTAssertEqual(AutoScanCamera.automatic.preferredDeviceType(closeUpAvailable: true), .builtInUltraWideCamera)
    }

    func testAutoScanFallsBackToWideWithoutCloseUpCapability() {
        XCTAssertEqual(AutoScanCamera.automatic.preferredDeviceType(closeUpAvailable: false), .builtInWideAngleCamera)
    }

    func testExplicitStandardPolicySelectsWideEvenWhenCloseUpIsAvailable() {
        XCTAssertEqual(AutoScanCamera.standard.preferredDeviceType(closeUpAvailable: true), .builtInWideAngleCamera)
    }

    func testMainLensPhotosStaySmallEnoughToSearch() {
        let sizes = [(1920, 1080), (4224, 2376), (8064, 4536)].map { CMVideoDimensions(width: $0.0, height: $0.1) }

        func widths(_ sizes: [CMVideoDimensions], _ lens: AVCaptureDevice.DeviceType) -> [Int32] {
            AutoScanCamera.photoDimensions(from: sizes, lens: lens).map(\.width)
        }
        XCTAssertEqual(widths(sizes, .builtInWideAngleCamera), [1920, 4224])
        XCTAssertEqual(widths(sizes, .builtInUltraWideCamera), [1920, 4224, 8064])
        XCTAssertEqual(widths([sizes[2]], .builtInWideAngleCamera), [8064])
    }

    @MainActor
    func testCoordinatorWithoutCameraReturnsUnavailable() async {
        let coordinator = CameraCaptureCoordinator()
        coordinator.focus(on: CGPoint(x: 0.2, y: 0.7))
        let result = await coordinator.captureFocusedPhoto(focusPoint: nil)
        guard case .failure(.unavailable) = result else { return XCTFail("Expected unavailable camera") }
    }
}
