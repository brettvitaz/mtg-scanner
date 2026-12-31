import UIKit
import XCTest
@testable import MTGScannerKit

final class TurnedPhotoTests: XCTestCase {
    func testQuarterTurnMovesTopLeftToTopRightAndMapsBack() throws {
        let photo = try makePhoto()

        let turned = try XCTUnwrap(TurnedPhoto(photo, degrees: 90, scale: 0.5))

        XCTAssertEqual(turned.size, CGSize(width: 200, height: 100))
        XCTAssertEqual(turned.shortSide, 100, accuracy: 0.01)
        XCTAssertTrue(try isRed(turned.image, at: CGPoint(x: 190, y: 10)))
        XCTAssertFalse(try isRed(turned.image, at: CGPoint(x: 10, y: 10)))
        let mark = turned.photoPoint(CGPoint(x: 190, y: 10))
        XCTAssertEqual(mark.x, 20, accuracy: 0.01)
        XCTAssertEqual(mark.y, 20, accuracy: 0.01)
        let back = turned.turnedPoint(mark)
        XCTAssertEqual(back.x, 190, accuracy: 0.01)
        XCTAssertEqual(back.y, 10, accuracy: 0.01)
        XCTAssertEqual(turned.photoArea(CGRect(x: 0, y: 0, width: 10, height: 10)), 400, accuracy: 0.01)
        let rect = turned.photoRect(CGRect(x: 180, y: 0, width: 20, height: 10))
        XCTAssertEqual(rect.minX, 0, accuracy: 0.01)
        XCTAssertEqual(rect.width, 20, accuracy: 0.01)
        XCTAssertEqual(rect.height, 40, accuracy: 0.01)
    }

    func testCornersOfTiltedPictureAreOutsidePhoto() throws {
        let turned = try XCTUnwrap(TurnedPhoto(try makePhoto(), degrees: 20))
        let center = CGPoint(x: turned.size.width / 2, y: turned.size.height / 2)

        XCTAssertGreaterThan(turned.size.width, 200)
        XCTAssertFalse(turned.isInsidePhoto(CGRect(x: 0, y: 0, width: 20, height: 20)))
        XCTAssertTrue(turned.isInsidePhoto(CGRect(x: center.x - 10, y: center.y - 10, width: 20, height: 20)))
    }

    /// 200 by 400 white, with a red top-left corner.
    private func makePhoto() throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 400), format: format).image {
            UIColor.white.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 200, height: 400))
            UIColor.red.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 50, height: 50))
        }
        return try XCTUnwrap(image.cgImage)
    }

    private func isRed(_ image: CGImage, at point: CGPoint) throws -> Bool {
        let pixel = try XCTUnwrap(image.cropping(to: CGRect(origin: point, size: CGSize(width: 1, height: 1))))
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return bytes[0] > 200 && bytes[1] < 60
    }
}
