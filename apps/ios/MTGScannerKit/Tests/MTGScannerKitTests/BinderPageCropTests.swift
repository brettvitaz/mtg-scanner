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
