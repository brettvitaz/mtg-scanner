import CoreGraphics
import XCTest
@testable import MTGScannerKit

final class StationCardSearchTests: XCTestCase {
    private let card = CGRect(x: 0.2, y: 0.3, width: 0.4, height: 0.3)
    private let stationFloorHole = CGRect(x: 0.45, y: 0.4, width: 0.09, height: 0.15)

    func testCardFoundInTheUprightLiveViewIsReportedInCameraCoordinates() throws {
        let boxes = StationCardSearch.liveBoxes(upright: { [box(self.card)] }, sideways: { [] })
        let found = try XCTUnwrap(boxes.first?.rect)
        // The top of the upright view is the left edge of the camera buffer.
        XCTAssertEqual(found.minX, 0.3, accuracy: 0.0001)
        XCTAssertEqual(found.minY, 0.4, accuracy: 0.0001)
        XCTAssertEqual(found.width, 0.3, accuracy: 0.0001)
        XCTAssertEqual(found.height, 0.4, accuracy: 0.0001)
    }

    func testLiveViewFallsBackToTheSidewaysCard() {
        let boxes = StationCardSearch.liveBoxes(upright: { [] }, sideways: { [box(self.card)] })
        XCTAssertEqual(boxes.map(\.rect), [card])
    }

    func testStationFloorHoleIsNotACard() {
        let hole = stationFloorHole
        XCTAssertTrue(StationCardSearch.liveBoxes(upright: { [box(hole)] }, sideways: { [box(hole)] }).isEmpty)
        XCTAssertNil(StationCardSearch.photoBox(upright: { [] }, sideways: { [box(hole)] }))
    }

    func testPhotoPrefersTheUprightCardAndKeepsSmallOnesForManualCapture() {
        let hole = stationFloorHole
        XCTAssertEqual(StationCardSearch.photoBox(upright: { [box(hole)] }, sideways: { [box(self.card)] }), hole)
    }

    func testPhotoFallsBackToTheSidewaysCardInPhotoCoordinates() throws {
        // A photo turned a quarter counter-clockwise: undo that turn on the box.
        let turned = CGRect(x: 0.3, y: 0.4, width: 0.3, height: 0.4)
        let found = try XCTUnwrap(StationCardSearch.photoBox(upright: { [] }, sideways: { [box(turned)] }))
        XCTAssertEqual(found.minX, 0.2, accuracy: 0.0001)
        XCTAssertEqual(found.minY, 0.3, accuracy: 0.0001)
        XCTAssertEqual(found.width, 0.4, accuracy: 0.0001)
        XCTAssertEqual(found.height, 0.3, accuracy: 0.0001)
    }

    private func box(_ rect: CGRect) -> CardBoundingBox { CardBoundingBox(rect: rect, confidence: 0.9) }
}
