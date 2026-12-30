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

    func testSingleCardInHand() async throws {
        let crops = try await crops(in: "hand_held_card.jpg")

        XCTAssertEqual(crops.count, 1)
    }

    func testSplitCardStaysWhole() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "IMG_1973", withExtension: "jpeg"))
        let service = try await makeService()
        let photo = try XCTUnwrap(UIImage(contentsOfFile: url.path))

        let crops = await service.detectAndCrop(image: photo).crops

        XCTAssertEqual(crops.count, 1)
        // Both halves' names run up the side of the whole card.
        let sideways = try XCTUnwrap(crops.first?.cgImage.flatMap { TurnedPhoto($0, degrees: 90) })
        let text = try readText(in: sideways.image)
        XCTAssertTrue(text.contains("Wear") && text.contains("Tear"), text)
    }

    func testPhotoWithoutCardsGivesNoCrops() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let blank = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 1600), format: format).image {
            UIColor.brown.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 1200, height: 1600))
        }
        let service = try await makeService()

        let result = await service.detectAndCrop(image: blank)

        XCTAssertEqual(result.crops.count, 0)
    }
}
