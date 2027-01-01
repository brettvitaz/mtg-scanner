import CoreGraphics
import XCTest
@testable import MTGScannerKit

/// The finds come from a screen recording of a still card under a still phone, in pixels of a 1004 x 1428 picture.
final class CardEdgeHoldTests: XCTestCase {
    private static let outer = CGRect(x: 251, y: 178, width: 548, height: 624.5)
    private static let border = CGRect(x: 258, y: 188, width: 532, height: 607)
    private static let frame = CGRect(x: 266, y: 188, width: 517, height: 598)
    private static let innerFrame = CGRect(x: 273, y: 212, width: 496, height: 568)

    /// What Vision found in each look: o = outer, b = border, f = frame, i = inner frame.
    private static let recording = "ooooofooooofooobofoooiofooooofbbibofobbbbfbbbo"

    func testTheOutlineOfAStillCardStaysStill() throws {
        let finds = try Self.recording.map { try find($0) }
        let outlines = follow(finds)
        XCTAssertEqual(outlines.count, finds.count)
        for (look, outline) in outlines.enumerated() {
            assertEqual(outline, Self.outer, accuracy: 1, "look \(look)")
        }
    }

    func testOneLargerFindDoesNotMoveTheOutline() {
        let larger = Self.outer.insetBy(dx: -20, dy: -20)
        for outline in follow([Self.outer, Self.outer, larger, Self.outer, Self.outer]) {
            assertEqual(outline, Self.outer, accuracy: 0.01)
        }
    }

    func testTheOutlineGrowsFromTheFrameToTheOuterEdge() throws {
        let finds = Array(repeating: Self.frame, count: 5) + Array(repeating: Self.outer, count: 30)
        assertEqual(try XCTUnwrap(follow(finds).last), Self.outer, accuracy: 1)
    }

    func testTheOutlineGoesToTheFrameWhenTheOuterEdgeIsNotSeenAgain() throws {
        let finds = [Self.outer] + Array(repeating: Self.frame, count: 60)
        assertEqual(try XCTUnwrap(follow(finds).last), Self.frame, accuracy: 1)
    }

    func testACardThatMovesAwayIsFollowed() {
        for shrinkPerLook in [0.0025, 0.005, 0.01] as [CGFloat] {
            let finds = (0..<40).map { look in Self.outer.scaled(by: 1 - shrinkPerLook * CGFloat(look)) }
            for (look, outline) in follow(finds).enumerated() {
                assertEqual(outline, finds[look], accuracy: 25, "look \(look) at \(shrinkPerLook)")
            }
        }
    }

    func testACardThatComesCloserIsFollowed() {
        let finds = (0..<40).map { look in Self.outer.scaled(by: 1 + 0.01 * CGFloat(look)) }
        for (look, outline) in follow(finds).enumerated() {
            assertEqual(outline, finds[look], accuracy: 25, "look \(look)")
        }
    }

    // MARK: - Helpers

    private func find(_ symbol: Character) throws -> CGRect {
        let finds: [Character: CGRect] = ["o": Self.outer, "b": Self.border, "f": Self.frame, "i": Self.innerFrame]
        return try XCTUnwrap(finds[symbol])
    }

    /// The outlines of a card that shows after its first look, at 30 looks per second.
    private func follow(_ finds: [CGRect]) -> [CGRect] {
        let tracker = CardTracker()
        tracker.confirmFrames = 1
        return finds.enumerated().compactMap { look, box in
            tracker.update(detections: [detection(box, at: TimeInterval(look) / 30)]).first?.boundingBox
        }
    }

    private func detection(_ box: CGRect, at timestamp: TimeInterval) -> DetectedCard {
        DetectedCard(
            boundingBox: box,
            topLeft: CGPoint(x: box.minX, y: box.maxY), topRight: CGPoint(x: box.maxX, y: box.maxY),
            bottomRight: CGPoint(x: box.maxX, y: box.minY), bottomLeft: CGPoint(x: box.minX, y: box.minY),
            confidence: 1, timestamp: timestamp)
    }

    private func assertEqual(
        _ box: CGRect, _ expected: CGRect, accuracy: CGFloat, _ message: String = "", line: UInt = #line
    ) {
        XCTAssertEqual(box.minX, expected.minX, accuracy: accuracy, message, line: line)
        XCTAssertEqual(box.maxX, expected.maxX, accuracy: accuracy, message, line: line)
        XCTAssertEqual(box.minY, expected.minY, accuracy: accuracy, message, line: line)
        XCTAssertEqual(box.maxY, expected.maxY, accuracy: accuracy, message, line: line)
    }
}

private extension CGRect {
    /// Keeps the middle in place.
    func scaled(by factor: CGFloat) -> CGRect {
        insetBy(dx: width * (1 - factor) / 2, dy: height * (1 - factor) / 2)
    }
}
