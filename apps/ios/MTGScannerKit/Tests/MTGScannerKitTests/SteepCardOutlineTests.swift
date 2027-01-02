import CoreGraphics
import Vision
import XCTest
@testable import MTGScannerKit

/// Cards that the live preview sees steeply from the side, so that their corners are far from right angles.
final class SteepCardOutlineTests: XCTestCase {
    /// From an upright photo of 787 x 1400 pixels. One corner is 21 degrees off a right angle.
    private let steepCard = [(563, 601), (758, 690), (604, 914), (386, 775)] as [(x: CGFloat, y: CGFloat)]
    /// A straight card with its lower right corner too far inside.
    private let wrongCorner = [(300, 500), (500, 500), (410, 779), (300, 779)] as [(x: CGFloat, y: CGFloat)]

    func testASteeplySeenCardGetsAnOutline() throws {
        let corners = inFrame(steepCard)
        let found = try outlines(of: corners)

        XCTAssertEqual(found.count, 1)
        let card = try XCTUnwrap(found.first).boundingBox
        let xs = corners.map(\.x), ys = corners.map(\.y)
        XCTAssertEqual(card.minX * 1920, try XCTUnwrap(xs.min()), accuracy: 15)
        XCTAssertEqual(card.maxX * 1920, try XCTUnwrap(xs.max()), accuracy: 15)
        XCTAssertEqual(card.minY * 1080, try XCTUnwrap(ys.min()), accuracy: 15)
        XCTAssertEqual(card.maxY * 1080, try XCTUnwrap(ys.max()), accuracy: 15)
    }

    func testAnOutlineWithAWrongCornerIsNoCard() throws {
        XCTAssertTrue(LiveRectangleSearch.canBeCard(observation(inFrame(steepCard))))
        XCTAssertFalse(LiveRectangleSearch.canBeCard(observation(inFrame(wrongCorner))))
    }

    func testTheArtOfASteeplySeenCardIsLeftOut() {
        // Between the card's sides, from an eighth to just over half of the way down.
        let (left, right) = ((steepCard[0], steepCard[3]), (steepCard[1], steepCard[2]))
        func point(_ across: CGFloat, _ down: CGFloat) -> (x: CGFloat, y: CGFloat) {
            let start = (x: left.0.x + (left.1.x - left.0.x) * down, y: left.0.y + (left.1.y - left.0.y) * down)
            let end = (x: right.0.x + (right.1.x - right.0.x) * down, y: right.0.y + (right.1.y - right.0.y) * down)
            return (start.x + (end.x - start.x) * across, start.y + (end.y - start.y) * across)
        }
        let card = observation(inFrame(steepCard))
        let art = observation(inFrame([point(0.08, 0.12), point(0.92, 0.12), point(0.92, 0.55), point(0.08, 0.55)]))

        let found = RectangleFilter().filter([art, card], isLandscape: false)

        XCTAssertEqual(found.count, 1)
        XCTAssertTrue(found.first === card)
    }

    // MARK: - Helpers

    private func outlines(of corners: [CGPoint]) throws -> [VNRectangleObservation] {
        let frame = try LiveFrame.make(showingShape: corners)
        var search = LiveRectangleSearch()
        var finds: [LiveRectangleSearch.Find] = []
        for _ in LiveRectangleSearch.parts { finds = search.finds(in: frame, at: 0, isLandscape: false) }
        return RectangleFilter().filter(finds.map(\.observation), isLandscape: false)
    }

    /// Turns the corners of an upright photo into pixels of the sensor's frame, from the bottom left.
    private func inFrame(_ corners: [(x: CGFloat, y: CGFloat)]) -> [CGPoint] {
        corners.map { CGPoint(x: $0.y / 1400 * 1920, y: $0.x / 787.5 * 1080) }
    }

    private func observation(_ corners: [CGPoint]) -> VNRectangleObservation {
        let points = corners.map { CGPoint(x: $0.x / 1920, y: $0.y / 1080) }
        let xs = points.map(\.x), ys = points.map(\.y)
        let left = xs.min() ?? 0, bottom = ys.min() ?? 0
        let observation = makeRectangleObservation(
            box: CGRect(x: left, y: bottom, width: (xs.max() ?? 0) - left, height: (ys.max() ?? 0) - bottom),
            confidence: 0.9)
        for (point, key) in zip(points, ["topLeft", "topRight", "bottomRight", "bottomLeft"]) {
            observation.setValue(point, forKey: key)
        }
        return observation
    }
}
