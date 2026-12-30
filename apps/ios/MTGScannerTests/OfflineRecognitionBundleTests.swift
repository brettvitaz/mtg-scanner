#if DEBUG
import UIKit
import XCTest
@testable import MTGScannerKit

@MainActor
final class OfflineRecognitionBundleTests: XCTestCase {
    func testStagedBundleRunsNativeEngineOnSyntheticJPEG() async throws {
        try XCTSkipUnless(
            Bundle.main.url(forResource: "OfflineRecognition", withExtension: nil) != nil,
            "Stage the optional offline recognizer assets to run this smoke test."
        )
        let size = CGSize(width: 280, height: 400)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.black.setFill()
            context.fill(CGRect(x: 20, y: 40, width: 240, height: 260))
        }
        let data = try XCTUnwrap(image.jpegData(compressionQuality: 0.97))
        let result = try await DebugOfflineEngine(log: nil).recognize(data).card
        XCTAssertNotNil(result.title)
        XCTAssertNil(result.foil)
        let id = "d5f5399a-26c6-4ecd-9715-f6440f6958f1"
        let details = try XCTUnwrap(OfflineCardDetails.Table.bundled()?.details(id: id))
        XCTAssertEqual(details.setName, "Double Masters 2022")
    }
}
#endif
