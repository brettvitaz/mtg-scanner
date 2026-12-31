import CoreImage
import UIKit
import XCTest
@testable import MTGScannerKit

/// These run the card model in the simulator. With the Mac's, whose boxes differ by a pixel or so, the search gives only
/// half of one of the split cards.
final class SplitCardCropTests: MultiCardCropTestCase {
    func testSplitCardStaysWhole() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "IMG_1973", withExtension: "jpeg"))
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
        let image = try XCTUnwrap(CIContext().createCGImage(slanted, from: photo.extent))

        let crops = await (try makeService()).detectAndCrop(image: UIImage(cgImage: image)).crops

        XCTAssertEqual(crops.count, 1)
        let sideways = try XCTUnwrap(crops.first?.cgImage.flatMap { TurnedPhoto($0, degrees: 90) })
        let text = try readText(in: sideways.image)
        XCTAssertTrue(text.contains("Wear") && text.contains("Tear"), text)
    }

    func testSplitCardsBesideAnotherCardStayWholeAndUpright() async throws {
        let service = try await Self.makeSimulatorService()
        let url = try XCTUnwrap(Bundle.module.url(forResource: "IMG_1973", withExtension: "jpeg"))
        let photo = try XCTUnwrap(UIImage(contentsOfFile: url.path))
        let splitCrops = await service.detectAndCrop(image: photo).crops
        let split = try XCTUnwrap(splitCrops.first)
        // Not the shared `binderCards()`, which may come from the Mac's model and then differ from Mac to Mac.
        let binderCrops = await service.detectAndCrop(image: try loadSample("binder_page_1.jpg")).crops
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
