import CoreImage
import UIKit
import XCTest
@testable import MTGScannerKit

final class SplitCardCropTests: MultiCardCropTestCase {
    func testSplitCardStaysWhole() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "IMG_1973", withExtension: "jpeg"))
        // With the Mac's model, the crop cuts through the top of the "Wear" title, so this uses the simulator's.
        let service = try await Self.makeSimulatorService()
        let photo = try XCTUnwrap(UIImage(contentsOfFile: url.path))

        let crops = await service.detectAndCrop(image: photo).crops

        XCTAssertEqual(crops.count, 1)
        // Both halves' names run up the side of the whole card.
        let sideways = try XCTUnwrap(crops.first?.cgImage.flatMap { TurnedPhoto($0, degrees: 90) })
        let text = try readText(in: sideways.image)
        XCTAssertTrue(text.contains("Wear") && text.contains("Tear"), text)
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
        let image = try XCTUnwrap(CIContext().createCGImage(
            slanted, from: photo.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        ))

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

    func testSplitCardsAloneGiveNoExtraHalves() async throws {
        let split = try await splitCard()
        let cards = [(980, 625), (1420, 625), (980, 1175), (1420, 1175)].map {
            PlacedCard(image: split, center: CGPoint(x: $0.0, y: $0.1))
        }

        let crops = try await Self.crops(in: drawnTable(cards, cardWidth: 380, size: table))

        XCTAssertEqual(crops.count, 4)
        try assertCardShaped(crops)
    }

    func testSplitCardMuchCloserToTheCameraGivesNoExtraHalf() async throws {
        let split = try await splitCard()
        let others = try await binderCards()
        let cards = [
            PlacedCard(image: others[0], center: CGPoint(x: 400, y: 300)),
            PlacedCard(image: others[1], center: CGPoint(x: 1000, y: 300)),
            PlacedCard(image: others[2], center: CGPoint(x: 1600, y: 300)),
            PlacedCard(image: split, center: CGPoint(x: 1000, y: 1150), degrees: 90, scale: 1.7)
        ]

        let crops = try await Self.crops(in: drawnTable(cards, cardWidth: 260, size: table))

        XCTAssertEqual(crops.count, 4)
        try assertCardShaped(crops)
    }

    private func splitCard() async throws -> UIImage {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "IMG_1973", withExtension: "jpeg"))
        let crops = try await Self.crops(in: try XCTUnwrap(UIImage(contentsOfFile: url.path)))
        return try XCTUnwrap(crops.first)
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
