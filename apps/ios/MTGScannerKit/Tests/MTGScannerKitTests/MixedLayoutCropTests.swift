import UIKit
import XCTest
@testable import MTGScannerKit

/// Cards on a table that don't all lie the same way.
final class MixedLayoutCropTests: MultiCardCropTestCase {
    private let table = CGSize(width: 2400, height: 1800)
    private let quarterTurns: [CGFloat] = [0, 90, 180, 270]

    func testUprightAndSidewaysCardsComeInReadingOrder() async throws {
        let service = try await makeService()
        let cards = try await binderCards()
        for sideways: CGFloat in [90, 270] {
            let photo = drawnTable([
                PlacedCard(image: cards[0], center: CGPoint(x: 400, y: 900)),
                PlacedCard(image: cards[1], center: CGPoint(x: 950, y: 900)),
                PlacedCard(image: cards[2], center: CGPoint(x: 1600, y: 900), degrees: sideways)
            ], cardWidth: 420, size: table)
            // The phone may misjudge which way is up, so the same table must give the same order at any turn.
            for turn: CGFloat in [0, 90] {
                let crops = await service.detectAndCrop(image: try turned(photo, turn)).crops

                XCTAssertEqual(crops.count, 3, "card at \(sideways), photo at \(turn)")
                try assertNames(["Liliana", "Sigarda", "Witness"], in: crops)
            }
        }
    }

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

    func testCutOffCardAtAnotherAngleIsLeftOut() async throws {
        let service = try await makeService()
        let cards = try await binderCards()
        let atCorner = [
            PlacedCard(image: cards[1], center: CGPoint(x: 700, y: 900)),
            PlacedCard(image: cards[2], center: CGPoint(x: 1250, y: 900)),
            PlacedCard(image: cards[3], center: CGPoint(x: 60, y: 300), degrees: 60)
        ]
        let atBottom = [
            PlacedCard(image: cards[1], center: CGPoint(x: 700, y: 800)),
            PlacedCard(image: cards[2], center: CGPoint(x: 1250, y: 800)),
            PlacedCard(image: cards[6], center: CGPoint(x: 1200, y: 1740), degrees: 160)
        ]
        for layout in [atCorner, atBottom] {
            let photo = drawnTable(layout, cardWidth: 420, size: table)

            let crops = await service.detectAndCrop(image: photo).crops

            XCTAssertEqual(crops.count, 2)
            try assertNames(["Sigarda", "Witness"], in: crops)
        }
    }

    func testWholeCardAtAnotherAngleStays() async throws {
        let service = try await makeService()
        let cards = try await binderCards()
        let photo = drawnTable([
            PlacedCard(image: cards[0], center: CGPoint(x: 500, y: 900)),
            PlacedCard(image: cards[1], center: CGPoint(x: 1050, y: 900)),
            PlacedCard(image: cards[2], center: CGPoint(x: 1800, y: 900), degrees: 45)
        ], cardWidth: 420, size: table)

        let crops = await service.detectAndCrop(image: photo).crops

        XCTAssertEqual(crops.count, 3)
        try assertNames(["Liliana", "Sigarda", "Witness"], in: crops)
    }

    func testWholeCardAtAnotherAngleStaysAtThePhotosEdge() async throws {
        let service = try await makeService()
        let cards = try await binderCards()
        // Reya Dawnbringer's colors are close to a card back's.
        for (degrees, distance): (CGFloat, CGFloat) in [(90, 218), (160, 380)] {
            let photo = drawnTable([
                PlacedCard(image: cards[0], center: CGPoint(x: 500, y: 600)),
                PlacedCard(image: cards[1], center: CGPoint(x: 1050, y: 600)),
                PlacedCard(image: cards[4], center: CGPoint(x: 1750, y: 1800 - distance), degrees: degrees)
            ], cardWidth: 420, size: table)

            let crops = await service.detectAndCrop(image: photo).crops

            XCTAssertEqual(crops.count, 3, "turned \(degrees)")
            try assertNames(["Liliana", "Sigarda", "Reya"], in: crops)
        }
    }

    private func binderCards() async throws -> [UIImage] {
        let cards = try await crops(in: "binder_page_1.jpg")
        return try XCTUnwrap(cards.count == 9 ? cards : nil)
    }

    private func turned(_ image: UIImage, _ degrees: CGFloat) throws -> UIImage {
        UIImage(cgImage: try XCTUnwrap(TurnedPhoto(try XCTUnwrap(image.cgImage), degrees: degrees)).image)
    }

    func testCardMuchCloserToTheCameraIsKept() async throws {
        let cards = try await binderCards()
        let photo = drawnTable([
            PlacedCard(image: cards[0], center: CGPoint(x: 400, y: 350)),
            PlacedCard(image: cards[1], center: CGPoint(x: 1000, y: 350)),
            PlacedCard(image: cards[2], center: CGPoint(x: 1600, y: 350)),
            PlacedCard(image: cards[4], center: CGPoint(x: 1000, y: 1200), scale: 1.7)
        ], cardWidth: 260, size: table)

        let found = await (try makeService()).detectAndCrop(image: photo).crops

        XCTAssertEqual(found.count, 4)
        try assertCardShaped(found)
    }

    func testCloserCardCutOffByThePhotosEdgeIsLeftOut() async throws {
        let cards = try await binderCards()
        let photo = drawnTable([
            PlacedCard(image: cards[0], center: CGPoint(x: 400, y: 350)),
            PlacedCard(image: cards[1], center: CGPoint(x: 1000, y: 350)),
            PlacedCard(image: cards[2], center: CGPoint(x: 1600, y: 350)),
            PlacedCard(image: cards[4], center: CGPoint(x: 1000, y: 1500), scale: 2)
        ], cardWidth: 260, size: table)

        let found = await (try makeService()).detectAndCrop(image: photo).crops

        XCTAssertEqual(found.count, 3)
    }

    func testOverlappingCardsAreNotTakenForASplitCard() async throws {
        let service = try await makeService()
        let cards = try await binderCards()
        let third = PlacedCard(image: cards[4], center: CGPoint(x: 1700, y: 800))
        for overlap in [0.05, 0.1, 0.2] as [CGFloat] {
            let photo = drawnTable(overlapping(cards[4], cards[5], by: overlap) + [third], cardWidth: 420, size: table)

            let found = await service.detectAndCrop(image: photo).crops

            XCTAssertEqual(found.count, 3, "\(overlap) covered")
        }
    }

    /// Without another card to compare with, this works only when the model finds both cards.
    func testTwoOverlappingCardsAloneAreNotTakenForASplitCard() async throws {
        let cards = try await binderCards()
        let photo = drawnTable(overlapping(cards[7], cards[3], by: 0.2), cardWidth: 420, size: table)

        let found = await (try makeService()).detectAndCrop(image: photo).crops

        XCTAssertEqual(found.count, 2)
    }

    /// Here the model finds only one of the two cards, so nothing shows that they are a pair.
    func testTwoOverlappingCardsAloneWhenTheModelFindsOnlyOne() async throws {
        let cards = try await binderCards()
        let photo = drawnTable(overlapping(cards[4], cards[5], by: 0.2), cardWidth: 420, size: table)

        let found = await (try makeService()).detectAndCrop(image: photo).crops

        // Not strict, as the model may find both cards on another chip.
        XCTExpectFailure("The two cards come out as one crop", strict: false)
        XCTAssertEqual(found.count, 2)
    }

    private func overlapping(_ left: UIImage, _ right: UIImage, by overlap: CGFloat) -> [PlacedCard] {
        [
            PlacedCard(image: left, center: CGPoint(x: 600, y: 700)),
            PlacedCard(image: right, center: CGPoint(x: 600 + 420 * (1 - overlap), y: 700))
        ]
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
