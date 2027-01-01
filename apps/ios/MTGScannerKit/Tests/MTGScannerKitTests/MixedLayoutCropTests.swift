import UIKit
import XCTest
@testable import MTGScannerKit

/// Cards on a table that don't all lie the same way.
final class MixedLayoutCropTests: MultiCardCropTestCase {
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

    /// Known limit: with the closer card 50 pixels lower, the other three are still lost.
    func testCloserCardAQuarterTurnFromTheOthersIsKept() async throws {
        let cards = try await binderCards()
        let photo = drawnTable([
            PlacedCard(image: cards[0], center: CGPoint(x: 400, y: 350)),
            PlacedCard(image: cards[1], center: CGPoint(x: 1000, y: 350)),
            PlacedCard(image: cards[2], center: CGPoint(x: 1600, y: 350)),
            PlacedCard(image: cards[4], center: CGPoint(x: 1000, y: 1150), degrees: 90, scale: 1.5)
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

    // Alone in a photo, two overlapping cards have about the outline of one split card.
    func testSidewaysPairsThatOverlapStayApart() async throws {
        let service = try await makeService()
        let cards = try await binderCards()
        for (first, second, overlap) in [(2, 7, 0.10), (3, 6, 0.15)] {
            let photo = drawnTable([
                PlacedCard(image: cards[first], center: CGPoint(x: 994, y: 610), degrees: 90),
                PlacedCard(image: cards[second], center: CGPoint(x: 994, y: 610 + 420 * (1 - overlap)), degrees: 90)
            ], cardWidth: 420, size: table)
            let crops = await service.detectAndCrop(image: photo).crops
            XCTAssertEqual(crops.count, 2, "Cards \(first) and \(second), overlapping by \(overlap)")
        }
    }

    func testOverlappingCardsAreNotTakenForASplitCard() async throws {
        let service = try await makeService()
        let cards = try await binderCards()
        let third = PlacedCard(image: cards[4], center: CGPoint(x: 1700, y: 800))
        for (overlap, others) in [(0.05, [third]), (0.1, [third]), (0.2, [third]), (0.2, [])]
            as [(CGFloat, [PlacedCard])] {
            let pair = [
                PlacedCard(image: cards[4], center: CGPoint(x: 600, y: 700)),
                PlacedCard(image: cards[5], center: CGPoint(x: 600 + 420 * (1 - overlap), y: 700))
            ]

            let found = await service.detectAndCrop(
                image: drawnTable(pair + others, cardWidth: 420, size: table)
            ).crops

            XCTAssertEqual(found.count, 2 + others.count, "\(overlap) covered, \(others.count) more")
        }
    }
}
