import XCTest
@testable import MTGScannerKit

final class CropOrientationTests: XCTestCase {
    private typealias Letters = CropOrientation.Letters

    func testEachCropFollowsItsOwnText() {
        let letters = [Letters(upright: 80), Letters(upright: 3, upsideDown: 60), Letters(upright: 90)]

        XCTAssertEqual(CropOrientation.upsideDown(letters), [false, true, false])
    }

    func testCropWithLittleTextFollowsTheOthers() {
        let letters = [Letters(upsideDown: 80), Letters(upright: 5), Letters(upsideDown: 70)]

        XCTAssertEqual(CropOrientation.upsideDown(letters), [true, true, true])
    }

    func testUnclearTextLeavesCropsAlone() {
        XCTAssertEqual(CropOrientation.upsideDown([Letters(upright: 20, upsideDown: 25), Letters()]), [false, false])
        XCTAssertEqual(CropOrientation.upsideDown([]), [])
    }
}
