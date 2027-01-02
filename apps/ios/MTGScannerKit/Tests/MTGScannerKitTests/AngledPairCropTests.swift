import UIKit
import XCTest
@testable import MTGScannerKit

/// Two cards on a table, seen from the side. The left one lies near the photo's edge, and the right one is turned by
/// about 30 degrees.
final class AngledPairCropTests: MultiCardCropTestCase {
    private let photo = CGSize(width: 1449, height: 2576)
    /// From the top left, clockwise.
    private let left = [(250, 1028), (625, 1052), (565, 1482), (100, 1447)]
    private let right = [(1040, 1105), (1395, 1280), (1105, 1680), (712, 1425)]

    /// The app searches the photo at several turns. In the one that suits the right card, the box around the left card
    /// reaches the photo's edge, although the card doesn't.
    func testCardNearTheEdgeIsNotTakenForACutOffOne() async throws {
        let witness = CGRect(x: 1983, y: 409, width: 747, height: 1040)
        let squee = CGRect(x: 1127, y: 2608, width: 766, height: 1082)
        let service = try await makeService()
        for (cards, shift) in [([witness, squee], 30), ([witness, squee], 60), ([squee, witness], 30)] {
            let picture = try table(with: cards, movedLeftBy: CGFloat(shift))

            let crops = await service.detectAndCrop(image: picture).crops

            XCTAssertEqual(crops.count, 2, "\(cards[0].width) wide card on the left, moved by \(shift)")
        }
    }

    /// Beside two whole cards, one is turned by 70 degrees and reaches over the photo's left edge with 12% of its
    /// length. A box around its name and art is card-shaped and doesn't reach the edge.
    func testCutOffCardDoesNotComeBackAsItsUpperHalf() async throws {
        let page = try loadSample("binder_page_1.jpg")
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        func card(_ place: CGRect) -> UIImage {
            UIGraphicsImageRenderer(size: place.size, format: format).image { _ in
                page.draw(at: CGPoint(x: -place.minX, y: -place.minY))
            }
        }
        let witness = card(CGRect(x: 1983, y: 409, width: 747, height: 1040))
        let squee = card(CGRect(x: 1127, y: 2608, width: 766, height: 1082))
        let width: CGFloat = 420, height = width * 88 / 63, angle = 70 * CGFloat.pi / 180
        let reach = (cos(angle) * width + sin(angle) * height) / 2
        let picture = drawnTable([
            PlacedCard(image: squee, center: CGPoint(x: reach - 0.12 * height, y: 1000), degrees: 70),
            PlacedCard(image: witness, center: CGPoint(x: 1180, y: 420)),
            PlacedCard(image: squee, center: CGPoint(x: 1180, y: 1400))
        ], cardWidth: width, size: CGSize(width: 1500, height: 2000))

        let crops = try await makeService().detectAndCrop(image: picture).crops

        XCTAssertEqual(crops.count, 2)
    }

    /// `cards` are places in `binder_page_1.jpg`.
    private func table(with cards: [CGRect], movedLeftBy shift: CGFloat) throws -> UIImage {
        let page = try loadSample("binder_page_1.jpg")
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        var picture = try XCTUnwrap(CIImage(image: drawnTable([], cardWidth: 1, size: photo)))
        for (place, corners) in zip(cards, [left, right]) {
            let card = UIGraphicsImageRenderer(size: place.size, format: format).image { _ in
                page.draw(at: CGPoint(x: -place.minX, y: -place.minY))
            }
            let points = corners.map { CIVector(x: CGFloat($0.0) - shift, y: photo.height - CGFloat($0.1)) }
            picture = try XCTUnwrap(CIImage(image: card)).applyingFilter("CIPerspectiveTransform", parameters: [
                "inputTopLeft": points[0], "inputTopRight": points[1],
                "inputBottomRight": points[2], "inputBottomLeft": points[3]
            ]).composited(over: picture)
        }
        // The card model on the Mac needs a picture with a color profile.
        return UIImage(cgImage: try XCTUnwrap(CIContext().createCGImage(
            picture, from: CGRect(origin: .zero, size: photo), format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        )))
    }
}
