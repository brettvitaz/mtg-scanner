import UIKit
import XCTest
@testable import MTGScannerKit

final class FaceDownCardCropTests: MultiCardCropTestCase {
    private let quarterTurns: [CGFloat] = [0, 90, 180, 270]

    func testFaceDownCardsAreLeftOutWhicheverWayTheyLie() async throws {
        let service = try await makeService()
        let cards = try await binderCards()
        for degrees in quarterTurns {
            let photo = drawnTable([
                PlacedCard(image: cards[0], center: CGPoint(x: 400, y: 900)),
                PlacedCard(image: try cardBack(), center: CGPoint(x: 1000, y: 900), degrees: degrees),
                PlacedCard(image: cards[1], center: CGPoint(x: 1700, y: 900))
            ], cardWidth: 420, size: table)

            let crops = await service.detectAndCrop(image: photo).crops

            XCTAssertEqual(crops.count, 2, "back at \(degrees)")
            try assertNames(["Liliana", "Sigarda"], in: crops)
        }
        let alone = drawnTable(
            [PlacedCard(image: try cardBack(), center: CGPoint(x: 1000, y: 900))], cardWidth: 420, size: table)
        let found = await service.detectAndCrop(image: alone).crops
        XCTAssertEqual(found.count, 1, "The model must see the drawn back as a card, or this test proves nothing")
    }

    func testCardBackMatchesBothWaysUp() throws {
        let back = try cardBack()
        for degrees: CGFloat in [0, 180] {
            let match = try XCTUnwrap(CardBackCheck.match(try XCTUnwrap(try turned(back, degrees).cgImage)))

            XCTAssertGreaterThan(match, 0.9, "turned \(degrees)")
        }
    }

    /// The coarse colors of a card back under a few sharp lines, without which the model sees no card.
    private func cardBack() throws -> UIImage {
        let size = CGSize(width: 630, height: 880)
        let pixels = CardBackCheck.referenceColors.map { UInt8($0) }
        let colors = try XCTUnwrap(CGImage(
            width: CardBackCheck.columns, height: CardBackCheck.rows, bitsPerComponent: 8, bitsPerPixel: 24,
            bytesPerRow: CardBackCheck.columns * 3, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: try XCTUnwrap(CGDataProvider(data: Data(pixels) as CFData)),
            decode: nil, shouldInterpolate: true, intent: .defaultIntent
        ))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.interpolationQuality = .high
            UIImage(cgImage: colors).draw(in: CGRect(origin: .zero, size: size))
            UIColor(red: 0.18, green: 0.16, blue: 0.15, alpha: 1).setStroke()
            let lines = [
                UIBezierPath(rect: CGRect(x: 4, y: 4, width: 622, height: 872)),
                UIBezierPath(rect: CGRect(x: 30, y: 30, width: 570, height: 820)),
                UIBezierPath(ovalIn: CGRect(x: 60, y: 75, width: 510, height: 745)),
                UIBezierPath(roundedRect: CGRect(x: 110, y: 170, width: 410, height: 100), cornerRadius: 20),
                UIBezierPath(roundedRect: CGRect(x: 180, y: 710, width: 270, height: 50), cornerRadius: 10)
            ]
            for line in lines {
                line.lineWidth = 8
                line.stroke()
            }
        }
    }
}
