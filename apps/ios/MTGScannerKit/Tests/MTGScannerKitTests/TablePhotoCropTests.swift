import UIKit
import XCTest
@testable import MTGScannerKit

final class TablePhotoCropTests: MultiCardCropTestCase {
    func testTablePhotosGiveEveryCard() async throws {
        // The Vision-only cropper finds nothing in `bad_crop.jpg`, which shows four cards.
        for (name, count) in ["artifacts/three_card_table.jpg": 3, "bad_crop.jpg": 4, "overlaping_9_cards.jpg": 9] {
            let crops = try await crops(in: name)

            XCTAssertEqual(crops.count, count, name)
            try assertCardShaped(crops)
        }
    }

    func testDarkCardOnADarkTableKeepsItsBottomLine() async throws {
        let crops = try await crops(in: "IMG_1625.png")

        XCTAssertEqual(crops.count, 7)
        let card = try XCTUnwrap(crops.dropFirst(3).first)
        try assertNames(["Pactdoll"], in: [card])
        // The card is about 220 pixels wide in this photo. The crop that cut its collector number off was 199.
        XCTAssertGreaterThan(card.cgImage?.width ?? 0, 212)
    }

    func testSingleCardInHand() async throws {
        let crops = try await crops(in: "hand_held_card.jpg")

        XCTAssertEqual(crops.count, 1)
    }

    func testCardShapedThingsThatAreNoCardsGiveNoCrops() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // The rectangle search only knows a card's shape in 9:16 photos.
        let notepads = UIGraphicsImageRenderer(size: CGSize(width: 1080, height: 1920), format: format).image {
            UIColor.brown.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 1080, height: 1920))
            UIColor.white.setFill()
            $0.fill(CGRect(x: 60, y: 600, width: 450, height: 630))
            $0.fill(CGRect(x: 570, y: 600, width: 450, height: 630))
        }
        let service = try await makeService()

        let found = await service.detectAndCrop(image: notepads)
        let rectangles = await CardCropService { nil }.detectAndCrop(image: notepads)

        XCTAssertEqual(found.crops.count, 0)
        XCTAssertGreaterThan(rectangles.crops.count, 0, "The picture must be one that fools the rectangle search")
    }
}
