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

    func testSplitCardsBesideAnotherCardStayWholeAndUpright() async throws {
        let service = try await makeService()
        let url = try XCTUnwrap(Bundle.module.url(forResource: "IMG_1973", withExtension: "jpeg"))
        let photo = try XCTUnwrap(UIImage(contentsOfFile: url.path))
        let splitCrops = await service.detectAndCrop(image: photo).crops
        let split = try XCTUnwrap(splitCrops.first)
        let binderCrops = try await crops(in: "binder_page_1.jpg")
        let ordinary = try XCTUnwrap(binderCrops.first)
        let row = [ordinary, split, split]
        let wide = try XCTUnwrap(drawnPage(
            row, cardWidth: 500, start: CGPoint(x: 300, y: 400), size: CGSize(width: 2230, height: 1600)).cgImage)
        let tall = try XCTUnwrap(drawnPage(
            row, cardWidth: 560, start: CGPoint(x: 280, y: 1080), size: CGSize(width: 2376, height: 4224)).cgImage)

        for page in [wide, tall] {
            let crops = await service.detectAndCrop(image: UIImage(cgImage: page)).crops

            XCTAssertEqual(crops.count, 3, "\(page.height) high")
            try assertCardShaped(crops)
            for crop in crops.dropFirst() {
                let sideways = try XCTUnwrap(crop.cgImage.flatMap { TurnedPhoto($0, degrees: 90) })
                let text = try readText(in: sideways.image)
                // Each half has its own rules text.
                XCTAssertTrue(text.contains("artifact") && text.contains("enchantment"), "\(page.height) high: \(text)")
            }
        }
    }

    /// Cards in a row on a plain page, as in a binder.
    private func drawnPage(_ cards: [UIImage], cardWidth: CGFloat, start: CGPoint, size: CGSize) -> UIImage {
        let card = CGSize(width: cardWidth, height: cardWidth * 88 / 63)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.59, green: 0.55, blue: 0.51, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (index, image) in cards.enumerated() {
                let left = start.x + CGFloat(index) * (cardWidth + 60)
                image.draw(in: CGRect(origin: CGPoint(x: left, y: start.y), size: card))
            }
        }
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
