import UIKit
import XCTest
@testable import MTGScannerKit

final class BinderPageCropTests: MultiCardCropTestCase {
    func testBinderPageGivesEveryCardInReadingOrder() async throws {
        let service = try await makeService()
        let crops = await service.detectAndCrop(image: try loadSample("binder_page_1.jpg")).crops

        XCTAssertEqual(crops.count, 9)
        try assertCardShaped(crops)
        try assertNames(["Liliana", "Sigarda", "Witness"], in: crops)
        for crop in crops {
            let backMatch = try XCTUnwrap(CardBackCheck.match(try XCTUnwrap(crop.cgImage)))
            XCTAssertLessThan(backMatch, 0.6, "A front must not pass for a card back")
        }
    }

    func testBinderPageIgnoresCardsCutOffOnFacingPage() async throws {
        let crops = try await crops(in: "artifacts/binder_page_spillover.jpg")

        XCTAssertEqual(crops.count, 9)
        try assertCardShaped(crops)
    }

    func testBinderPageThatFillsThePhotoKeepsEveryCard() async throws {
        let service = try await makeService()
        // The file holds the page lying on its side.
        let stored = try XCTUnwrap(try loadSample("binder_page_1.jpg").cgImage)
        let photo = try XCTUnwrap(TurnedPhoto(stored, degrees: 90)).image
        let cards = CGRect(x: 275, y: 380, width: 2509, height: 3346)
        for margin: CGFloat in [0, 5, 10, 20] {
            let page = try XCTUnwrap(photo.cropping(to: cards.insetBy(dx: -margin, dy: -margin)))

            let crops = await service.detectAndCrop(image: UIImage(cgImage: page)).crops

            XCTAssertEqual(crops.count, 9, "\(margin) pixels around the cards")
        }
    }

    func testBinderPagePhotographedAtAnyAngle() async throws {
        let service = try await makeService()
        let page = try XCTUnwrap(try loadSample("binder_page_1.jpg").cgImage)
        for degrees: CGFloat in [45, 180] {
            let turned = try XCTUnwrap(TurnedPhoto(page, degrees: degrees, scale: 0.6))

            let crops = await service.detectAndCrop(image: UIImage(cgImage: turned.image)).crops

            XCTAssertEqual(crops.count, 9, "turned \(degrees)")
            // Whichever way the page lies, the cards come out upright and in the page's own order.
            try assertNames(["Liliana", "Sigarda", "Witness"], in: crops)
        }
    }
}
