import UIKit
import XCTest
@testable import MTGScannerKit

/// Two overlapping cards alone in a photo have about the outline of one split card. The cards are cut at fixed places
/// and a stand-in for the card model gives the boxes, because the real model's boxes differ between chips.
final class OverlappingPairCropTests: MultiCardCropTestCase {
    /// The boxes are a little off, so the area searched first cuts the pair off and its outline is too short for a
    /// split card. The larger areas show an outline that would do, but may not count on their own. Mirrored text can't
    /// be read, so it doesn't help here.
    func testOutlineFromOnlyTheLargerAreasIsNoSplitCard() async throws {
        let service = CardCropService { { DrawnPair.boxes(in: $0).map(Self.off) } }
        let crops = await service.detectAndCrop(image: try overlappingPair(isMirrored: true)).crops

        XCTAssertEqual(crops.count, 2)
    }

    /// Here every area shows the outline of a split card, and only the text tells the cards apart.
    func testPairWithTheOutlineOfASplitCardGivesBothCards() async throws {
        let service = CardCropService { { DrawnPair.boxes(in: $0) } }

        let crops = await service.detectAndCrop(image: try overlappingPair()).crops

        XCTAssertEqual(crops.count, 2)
        try assertNames(["Witness", "Squee"], in: crops)
    }

    /// A split card that lies sideways and fills much of the photo. The model only sees its halves, each as a card.
    func testSplitCardThatIsFoundAsTwoCardsStaysWhole() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "IMG_1973", withExtension: "jpeg"))
        let photo = try XCTUnwrap(UIImage(contentsOfFile: url.path))
        let card = cut(CGRect(x: 480, y: 975, width: 1245, height: 1665), from: photo)
        let picture = drawnTable(
            [PlacedCard(image: card, center: CGPoint(x: 1200, y: 900), degrees: 90)], cardWidth: 900, size: table
        )
        let service = CardCropService { { DrawnPair.boxes(in: $0) } }

        let crops = await service.detectAndCrop(image: picture).crops

        XCTAssertEqual(crops.count, 1)
        let sideways = try XCTUnwrap(crops.first?.cgImage.flatMap { TurnedPhoto($0, degrees: 90) })
        let text = try readText(in: sideways.image)
        XCTAssertTrue(text.contains("Wear") && text.contains("Tear"), text)
    }

    /// Two upright cards that touch look like such a split card, and nothing that can be read proves one.
    func testTouchingUprightCardsWithoutReadableTextStayApart() async throws {
        let page = try loadSample("binder_page_1.jpg")
        let places = [
            CGRect(x: 1983, y: 409, width: 747, height: 1040), CGRect(x: 1127, y: 2608, width: 766, height: 1082)
        ]
        let cards = places.enumerated().map { index, place in
            PlacedCard(
                image: cut(place, from: page).withHorizontallyFlippedOrientation(),
                center: CGPoint(x: 850 + CGFloat(index) * 700, y: 900)
            )
        }
        let service = CardCropService { { DrawnPair.boxes(in: $0) } }

        let crops = await service.detectAndCrop(image: drawnTable(cards, cardWidth: 700, size: table)).crops

        XCTAssertEqual(crops.count, 2)
    }

    /// The card that the model misses is cut out here.
    func testOtherHalfIsAtTheOtherEnd() {
        let pair = CGRect(x: 100, y: 200, width: 590, height: 800)
        let top = CGRect(x: 100, y: 200, width: 590, height: 420), bottom = top.offsetBy(dx: 0, dy: 380)
        XCTAssertEqual(MultiCardSearch.otherHalf(of: pair, besides: top), bottom)
        XCTAssertEqual(MultiCardSearch.otherHalf(of: pair, besides: bottom), top)

        let turned = CGRect(x: 200, y: 100, width: 800, height: 590)
        let left = CGRect(x: 200, y: 100, width: 420, height: 590), right = left.offsetBy(dx: 380, dy: 0)
        XCTAssertEqual(MultiCardSearch.otherHalf(of: turned, besides: left), right)
        XCTAssertEqual(MultiCardSearch.otherHalf(of: turned, besides: right), left)
    }

    private func overlappingPair(isMirrored: Bool = false) throws -> UIImage {
        let page = try loadSample("binder_page_1.jpg")
        func card(_ place: CGRect) -> UIImage {
            let card = cut(place, from: page)
            return isMirrored ? card.withHorizontallyFlippedOrientation() : card
        }
        let width: CGFloat = 420
        return drawnTable([
            PlacedCard(
                image: card(CGRect(x: 1983, y: 409, width: 747, height: 1040)),
                center: CGPoint(x: 900, y: 650), degrees: 90
            ),
            PlacedCard(
                image: card(CGRect(x: 1127, y: 2608, width: 766, height: 1082)),
                center: CGPoint(x: 900, y: 650 + width * 0.95), degrees: 90
            )
        ], cardWidth: width, size: table)
    }

    /// Too short by 8% and too high by 8.5%. With 7.5 to 9.5%, the larger areas still show the outline and the first
    /// one doesn't.
    private static func off(_ box: CardBoundingBox) -> CardBoundingBox {
        let height = box.rect.height * 0.92
        return CardBoundingBox(
            rect: CGRect(
                x: box.rect.minX, y: box.rect.minY - height * 0.085, width: box.rect.width, height: height
            ),
            confidence: box.confidence
        )
    }

    private func cut(_ place: CGRect, from page: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: place.size, format: format).image { _ in
            page.draw(at: CGPoint(x: -place.minX, y: -place.minY))
        }
    }
}

/// Finds two cards that stand upright side by side on `drawnTable`. Like the real model, it doesn't see cards that lie
/// on their side.
private enum DrawnPair {
    /// The boxes of the cards that are whole in `picture`, normalized with a top-left origin.
    static func boxes(in picture: CGImage) -> [CardBoundingBox] {
        guard let pair = DrawnTable.boxOfCards(in: picture, minimumFill: 0.85), pair.width > pair.height else {
            return []
        }
        let card = CGSize(width: pair.height * 63 / 88, height: pair.height)
        let size = CGSize(width: picture.width, height: picture.height)
        return [pair.minX, pair.maxX - card.width]
            .map { CGRect(origin: CGPoint(x: $0, y: pair.minY), size: card) }
            .filter { $0.minX > 0 && $0.minY > 0 && $0.maxX < size.width && $0.maxY < size.height }
            .map { $0.applying(CGAffineTransform(scaleX: 1 / size.width, y: 1 / size.height)) }
            .map { CardBoundingBox(rect: $0, confidence: 0.95) }
    }
}
