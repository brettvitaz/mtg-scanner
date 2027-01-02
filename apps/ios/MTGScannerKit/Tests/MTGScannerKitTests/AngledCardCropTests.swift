import UIKit
import XCTest
@testable import MTGScannerKit

/// A card seen from the side looks shorter than a card, and its sides run together.
final class AngledCardCropTests: MultiCardCropTestCase {
    private let photo = CGSize(width: 1800, height: 2400)

    func testOutlinesOfAngledCardsAreCards() {
        for degrees in [0, 20, 35, 40] as [CGFloat] {
            XCTAssertTrue(AngledCardShape.isCard(corners(tiltedBy: degrees), photo: photo), "\(degrees) degrees")
        }
    }

    func testOtherOutlinesAreNoCards() {
        // A card cut off at the bottom is as short as an angled one, but its sides don't run together.
        let cutOff = corners(CGSize(width: 630, height: 720), tiltedBy: 0)
        XCTAssertFalse(AngledCardShape.isCard(cutOff, photo: photo))
        // One corner far inside the card.
        var bent = corners(tiltedBy: 0)
        bent[2].x -= 200
        XCTAssertFalse(AngledCardShape.isCard(bent, photo: photo))
        // As wide as tall or wider, so the crop might lie on its side.
        for degrees in [46, 50, 55] as [CGFloat] {
            XCTAssertFalse(AngledCardShape.isCard(corners(tiltedBy: degrees), photo: photo), "\(degrees) degrees")
        }
    }

    func testAngledCardIsStraightened() async throws {
        let service = CardCropService { { picture in
            guard let box = DrawnTable.boxOfCards(in: picture, minimumFill: 0.8), box.height > box.width else {
                return []
            }
            let scale = CGAffineTransform(scaleX: 1 / CGFloat(picture.width), y: 1 / CGFloat(picture.height))
            return [CardBoundingBox(rect: box.applying(scale), confidence: 0.95)]
        } }
        let crops = await service.detectAndCrop(image: try angledCard()).crops

        XCTAssertEqual(crops.count, 1)
        // The table shows in the upper corners of a crop that wasn't straightened.
        let crop = try XCTUnwrap(crops.first?.cgImage)
        for x in [0.06, 0.94] {
            XCTAssertLessThan(try brightness(of: crop, at: CGPoint(x: x, y: 0.05)), 90)
        }
    }

    /// A black-bordered card on a table, seen from 35 degrees to the side.
    private func angledCard() throws -> UIImage {
        let page = try loadSample("binder_page_1.jpg")
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let drawnCard = UIGraphicsImageRenderer(size: CGSize(width: 747, height: 1040), format: format).image { _ in
            page.draw(at: CGPoint(x: -1983, y: -409))
        }
        let card = try XCTUnwrap(CIImage(image: drawnCard))
        let corners = corners(tiltedBy: 35).map {
            CIVector(x: $0.x + photo.width / 2, y: photo.height / 2 - $0.y)
        }
        let drawn = card.applyingFilter("CIPerspectiveTransform", parameters: [
            "inputTopLeft": corners[0], "inputTopRight": corners[1],
            "inputBottomRight": corners[2], "inputBottomLeft": corners[3]
        ])
        let table = CIImage(image: drawnTable([], cardWidth: 1, size: photo))
        let picture = drawn.composited(over: try XCTUnwrap(table))
        return UIImage(cgImage: try XCTUnwrap(
            CIContext().createCGImage(picture, from: CGRect(origin: .zero, size: photo))
        ))
    }

    /// The corners of a card whose upper edge is tilted away from a phone's main camera, from the photo's center.
    private func corners(
        _ card: CGSize = CGSize(width: 630, height: 880), tiltedBy degrees: CGFloat
    ) -> [CGPoint] {
        let angle = degrees * .pi / 180, focalLength = 0.65 * hypot(photo.width, photo.height)
        return [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { (side: CGFloat, end: CGFloat) in
            let y = end * card.height / 2
            let scale = focalLength / (focalLength - y * sin(angle))
            return CGPoint(x: side * card.width / 2 * scale, y: y * cos(angle) * scale)
        }
    }

    /// From 0 to 255.
    private func brightness(of image: CGImage, at place: CGPoint) throws -> UInt8 {
        let spot = CGRect(
            x: place.x * CGFloat(image.width) - 4, y: place.y * CGFloat(image.height) - 4, width: 8, height: 8
        )
        var pixel: [UInt8] = [0]
        CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        )?.draw(try XCTUnwrap(image.cropping(to: spot)), in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel[0]
    }
}
