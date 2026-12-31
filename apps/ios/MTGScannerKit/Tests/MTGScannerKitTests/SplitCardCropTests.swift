import CoreImage
import UIKit
import XCTest
@testable import MTGScannerKit

final class SplitCardCropTests: MultiCardCropTestCase {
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

    /// The model's boxes differ by about this much from one kind of chip to another.
    func testSplitCardStaysWholeWhenTheModelsBoxesShift() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "IMG_1973", withExtension: "jpeg"))
        let photo = try XCTUnwrap(UIImage(contentsOfFile: url.path))
        let shiftsInPercent = [
            CGRect(x: -1, y: 0, width: 0, height: 1), CGRect(x: 1, y: -1, width: -2, height: 2)
        ]
        for shift in shiftsInPercent {
            let service = try await makeService { box in
                CGRect(
                    x: box.minX + box.width * shift.origin.x / 100, y: box.minY + box.height * shift.origin.y / 100,
                    width: box.width * (1 + shift.size.width / 100), height: box.height * (1 + shift.size.height / 100)
                )
            }

            let crops = await service.detectAndCrop(image: photo).crops

            XCTAssertEqual(crops.count, 1)
            // The whole card is about 1300 pixels wide in this photo. Crops that cut its title were 1240 or less.
            XCTAssertGreaterThan(crops.first?.cgImage?.width ?? 0, 1270, "Moved by \(shift)")
        }
    }

    func testSplitCardAtASlantGivesOneWholeCrop() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "IMG_1973", withExtension: "jpeg"))
        let upright = try XCTUnwrap(UIImage(contentsOfFile: url.path)?.cgImage)
        let photo = CIImage(cgImage: upright)
        let size = photo.extent.size
        let slanted = photo.applyingFilter("CIPerspectiveTransform", parameters: [
            "inputTopLeft": CIVector(x: size.width * 0.12, y: size.height * 0.9),
            "inputTopRight": CIVector(x: size.width * 0.88, y: size.height * 0.9),
            "inputBottomLeft": CIVector(x: 0, y: 0), "inputBottomRight": CIVector(x: size.width, y: 0)
        ]).composited(over: CIImage(color: .gray).cropped(to: photo.extent))
        let image = try XCTUnwrap(CIContext().createCGImage(slanted, from: photo.extent))

        let crops = await (try makeService()).detectAndCrop(image: UIImage(cgImage: image)).crops

        XCTAssertEqual(crops.count, 1)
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
        let ordinary = try await binderCards()[0]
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
                // Each half has its own rules text. The foil makes single letters of the longer words hard to read.
                XCTAssertEqual(text.components(separatedBy: "Destroy").count, 3, "\(page.height) high: \(text)")
            }
        }
    }

    /// Cards in a row on a plain page, as in a binder.
    private func drawnPage(_ cards: [UIImage], cardWidth: CGFloat, start: CGPoint, size: CGSize) -> UIImage {
        let placed = cards.enumerated().map { index, image in
            PlacedCard(image: image, center: CGPoint(
                x: start.x + CGFloat(index) * (cardWidth + 60) + cardWidth / 2, y: start.y + cardWidth * 44 / 63
            ))
        }
        return drawnTable(placed, cardWidth: cardWidth, size: size)
    }
}
