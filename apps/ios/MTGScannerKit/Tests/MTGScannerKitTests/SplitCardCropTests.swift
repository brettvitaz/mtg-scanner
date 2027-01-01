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
        try assertShowsBothHalves(crops.first)
    }

    /// The model's boxes differ by about this much from one kind of chip to another.
    func testSplitCardStaysWholeWhenTheModelsBoxesShift() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "IMG_1973", withExtension: "jpeg"))
        let photo = try XCTUnwrap(UIImage(contentsOfFile: url.path))
        let shiftsInPercent = [
            CGRect(x: -1, y: 0, width: 0, height: 1), CGRect(x: 1, y: -1, width: -2, height: 2)
        ]
        for shift in shiftsInPercent {
            let service = try await Self.makeSimulatorService { box in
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
        let crops = await (try makeService()).detectAndCrop(image: try slantedSplitCard(inset: 0.13)).crops

        XCTAssertEqual(crops.count, 1)
        try assertShowsBothHalves(crops.first)
    }

    /// Known limit: the Mac's model confirms only one half at this slant, and the crop then shows just that half.
    func testSplitCardAtAnotherSlantGivesOneWholeCropWithTheSimulatorsModel() async throws {
        let service = try await Self.makeSimulatorService()

        let crops = await service.detectAndCrop(image: try slantedSplitCard(inset: 0.12)).crops

        XCTAssertEqual(crops.count, 1)
        try assertShowsBothHalves(crops.first)
    }

    /// The photo of a split card with its top edge moved in by `inset` of the width on both sides.
    private func slantedSplitCard(inset: CGFloat) throws -> UIImage {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "IMG_1973", withExtension: "jpeg"))
        let photo = CIImage(cgImage: try XCTUnwrap(UIImage(contentsOfFile: url.path)?.cgImage))
        let size = photo.extent.size
        let slanted = photo.applyingFilter("CIPerspectiveTransform", parameters: [
            "inputTopLeft": CIVector(x: size.width * inset, y: size.height * 0.9),
            "inputTopRight": CIVector(x: size.width * (1 - inset), y: size.height * 0.9),
            "inputBottomLeft": CIVector(x: 0, y: 0), "inputBottomRight": CIVector(x: size.width, y: 0)
        ]).composited(over: CIImage(color: .gray).cropped(to: photo.extent))
        // The Mac's model needs a picture with a color profile.
        return UIImage(cgImage: try XCTUnwrap(CIContext().createCGImage(
            slanted, from: photo.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        )))
    }

    /// Both halves' names run up the side of the whole card.
    private func assertShowsBothHalves(
        _ crop: UIImage?, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let sideways = try XCTUnwrap(crop?.cgImage.flatMap { TurnedPhoto($0, degrees: 90) })
        let text = try readText(in: sideways.image)
        XCTAssertTrue(text.contains("Wear") && text.contains("Tear"), text, file: file, line: line)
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
