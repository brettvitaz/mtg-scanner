import CoreGraphics
import XCTest
@testable import MTGScannerKit

final class CardTrackerTests: XCTestCase {
    private let card = CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)

    func testAClearMoveIsFollowedAtOnce() throws {
        let moved = card.offsetBy(dx: 0.02, dy: 0)
        XCTAssertEqual(try outline(after: moved).midX, moved.midX, accuracy: 0.0001)
    }

    func testATinyMoveIsIgnored() throws {
        let shaken = card.offsetBy(dx: 0.001, dy: 0)
        XCTAssertEqual(try outline(after: shaken).midX, card.midX, accuracy: 0.0001)
    }

    func testASmallMoveIsSmoothed() throws {
        let moved = card.offsetBy(dx: 0.004, dy: 0)
        XCTAssertEqual(try outline(after: moved).midX, card.midX + 0.002, accuracy: 0.0001)
    }

    // Vision sometimes finds a card's inner frame instead of its border, which moves only some of its edges.
    func testASingleEdgeThatJumpsIsSmoothed() throws {
        let inner = CGRect(x: 0.42, y: 0.4, width: 0.18, height: 0.2)
        XCTAssertEqual(try outline(after: inner).minX, 0.404, accuracy: 0.0001)
    }

    func testAnEarlierLookKeepsTheOutlineWithoutMovingIt() throws {
        let tracker = confirmedTracker()
        let earlier = card.offsetBy(dx: 0.02, dy: 0)
        var outlines: [DetectedCard] = []
        for _ in 0..<20 { outlines = tracker.update(detections: [detection(earlier, at: 5)]) }
        XCTAssertEqual(try XCTUnwrap(outlines.first).boundingBox.midX, card.midX, accuracy: 0.0001)
    }

    private func outline(after box: CGRect) throws -> CGRect {
        try XCTUnwrap(confirmedTracker().update(detections: [detection(box, at: 11)]).first).boundingBox
    }

    /// Shows the card after ten looks, the last one at 10 seconds.
    private func confirmedTracker() -> CardTracker {
        let tracker = CardTracker()
        for time in 1...10 { _ = tracker.update(detections: [detection(card, at: TimeInterval(time))]) }
        return tracker
    }

    private func detection(_ box: CGRect, at timestamp: TimeInterval) -> DetectedCard {
        DetectedCard(
            boundingBox: box,
            topLeft: CGPoint(x: box.minX, y: box.maxY), topRight: CGPoint(x: box.maxX, y: box.maxY),
            bottomRight: CGPoint(x: box.maxX, y: box.minY), bottomLeft: CGPoint(x: box.minX, y: box.minY),
            confidence: 1, timestamp: timestamp)
    }
}
