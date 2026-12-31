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

        XCTAssertEqual(AutoScanCamera.standard.photoDimensions(from: sizes).map(\.width), [1920, 4224])
        XCTAssertEqual(AutoScanCamera.automatic.photoDimensions(from: sizes).map(\.width), [1920, 4224, 8064])
        XCTAssertEqual(AutoScanCamera.standard.photoDimensions(from: [sizes[2]]).map(\.width), [8064])
    }

    @MainActor
    func testMainCameraInTableIsOffUntilTurnedOnAndIsRemembered() throws {
        let name = "main-camera-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let model = AppModel(preferences: defaults)

        XCTAssertFalse(model.debugMainCameraInTable)
        model.debugMainCameraInTable = true

        XCTAssertTrue(AppModel(preferences: defaults).debugMainCameraInTable)
    }

    @MainActor
    func testCoordinatorWithoutCameraReturnsUnavailable() async {
        let coordinator = CameraCaptureCoordinator()
        coordinator.focus(on: CGPoint(x: 0.2, y: 0.7))
        let result = await coordinator.captureFocusedPhoto(focusPoint: nil)
        guard case .failure(.unavailable) = result else { return XCTFail("Expected unavailable camera") }
    }
}
