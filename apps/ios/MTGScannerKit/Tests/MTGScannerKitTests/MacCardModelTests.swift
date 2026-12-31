import CoreGraphics
import XCTest
@testable import MTGScannerKit

/// The photo tests can use the card model on the Mac instead of the simulator's, so both must see the same cards.
final class MacCardModelTests: MultiCardCropTestCase {
    /// Boxes near the detector's threshold may pass it in only one of the two.
    private static let clearConfidence = CardCropService.modelConfidence + 0.05

    func testMacAndSimulatorSeeTheSameCards() async throws {
        guard let mac = try MacCardModel.ifRunning() else {
            throw XCTSkip("Runs with scripts/with-card-model.sh, as in the make targets")
        }
        let detectInSimulator = try await Self.simulatorDetector()
        let page = try XCTUnwrap(try loadSample("binder_page_1.jpg").cgImage)
        let size = CGSize(width: page.width, height: page.height)
        var compared = 0
        for region in MultiCardSearch.regions(for: size, shortSide: min(size.width, size.height)) {
            let picture = try XCTUnwrap(page.cropping(to: region))
            let onMac = mac.detect(in: picture), inSimulator = detectInSimulator(picture)
            for (boxes, others) in [(onMac, inSimulator), (inSimulator, onMac)] {
                for box in boxes where box.confidence >= Self.clearConfidence {
                    let match = others.max { overlap($0, box) < overlap($1, box) }
                    let same = try XCTUnwrap(match, "Only one model sees a card in \(region)")
                    XCTAssertGreaterThan(overlap(same, box), 0.95, "\(region)")
                    XCTAssertEqual(same.confidence, box.confidence, accuracy: 0.05, "\(region)")
                    compared += 1
                }
            }
        }
        XCTAssertGreaterThan(compared, 20, "Too few cards to compare")
    }

    private func overlap(_ first: CardBoundingBox, _ second: CardBoundingBox) -> Float {
        YOLOCardDetector.iou(first.rect, second.rect)
    }
}
