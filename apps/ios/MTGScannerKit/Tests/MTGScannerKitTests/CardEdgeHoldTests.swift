import CoreGraphics
import XCTest
@testable import MTGScannerKit

/// The finds come from two screen recordings of a still card under a still phone, in pixels of a 1004 x 1428 picture.
final class CardEdgeHoldTests: XCTestCase {
    private static let outer = CGRect(x: 251, y: 178, width: 548, height: 624.5)
    private static let border = CGRect(x: 258, y: 188, width: 532, height: 607)
    private static let frame = CGRect(x: 266, y: 188, width: 517, height: 598)
    private static let innerFrame = CGRect(x: 273, y: 212, width: 496, height: 568)

    /// What Vision found in each look: o = outer, b = border, f = frame, i = inner frame.
    private static let recording = "ooooofooooofooobofoooiofooooofbbibofobbbbfbbbo"

    /// The second recording. e = card's edge, t = the same a little taller, g = a little beside the card,
    /// p and q = inner frames that stick out a little.
    private static let secondFinds: [Character: CGRect] = [
        "e": CGRect(x: 217.5, y: 347.5, width: 581, height: 752.5),
        "t": CGRect(x: 217.5, y: 340, width: 577.5, height: 759.5),
        "g": CGRect(x: 208.5, y: 330, width: 598.5, height: 779.5),
        "p": CGRect(x: 284, y: 342, width: 500, height: 743.5),
        "q": CGRect(x: 262.5, y: 343.5, width: 526, height: 746.5)
    ]
    private static let secondRecording =
        "eeepeeeeepeeeeepeeeeepeeeeepeeeeepeeeeepeeeeepeeeeepeeeggqqggggqqqttggggggggg"
        + "ggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggg"
        + "gggggggggggggggggggggggggggggggggggggggggggggggqqtttttetetttetttttttttttetttg"
        + "gggggggggtteqeeeeeqqgtttttttttttttttttggggggggggggggggggggggggggggggggggggggg"
        + "gggggggggggggggggggggggggggggggggggggggggggggetetqeeeeeqeeegggggggggggggggggg"

    /// Vision finds a slightly larger outline for seconds at a time. The outline may go there once, but not back and
    /// forth. It moved in 102 of these looks before.
    func testTheOutlineSettlesWhenFindsAlternateForLong() throws {
        let finds = try Self.secondRecording.map { try XCTUnwrap(Self.secondFinds[$0]) }
        let outlines = follow(finds)
        XCTAssertEqual(outlines.count, finds.count)
        let moves = zip(outlines, outlines.dropFirst()).filter { largestDifference($0, $1) > 0.5 }
        XCTAssertLessThanOrEqual(moves.count, 12)
    }

    func testASlightlySmallerCardInTheSamePlaceShowsAfterAWhile() throws {
        let card = Self.outer.scaled(by: CGFloat(0.95).squareRoot())
        let finds = Array(repeating: Self.outer, count: 30) + Array(repeating: card, count: 120)
        assertEqual(try XCTUnwrap(follow(finds).last), card, accuracy: 1)
    }

    func testAMovingCardIsFollowedAlsoWhenSomeFindsAreInnerFrames() {
        for step in [1, 3, 8] as [CGFloat] {
            let places = (0..<60).map { Self.outer.offsetBy(dx: step * CGFloat($0), dy: 0) }
            let finds = places.enumerated().map { look, place in
                look % 3 == 2 ? Self.frame.offsetBy(dx: step * CGFloat(look), dy: 0) : place
            }
            for (look, outline) in follow(finds).enumerated() {
                assertEqual(outline, places[look], accuracy: 25, "look \(look) at \(step)")
            }
        }
    }

    func testTheOutlineOfAMovingCardKeepsItsSizeWhileOnlyInnerFramesAreFound() {
        let finds = (0..<60).map { look in
            (look % 6 < 2 ? Self.outer : Self.frame).offsetBy(dx: 8 * CGFloat(look), dy: 0)
        }
        for (look, outline) in follow(finds).enumerated() {
            XCTAssertEqual(outline.minY, Self.outer.minY, accuracy: 1, "look \(look)")
            XCTAssertEqual(outline.maxY, Self.outer.maxY, accuracy: 1, "look \(look)")
        }
    }

    func testATurnedCardIsFollowedAlsoWhenItsUprightBoxStaysTheSame() throws {
        for lookCount in [1, 30, 90] {
            let turn = (1...lookCount).map { -3 + 6 * Double($0) / Double(lookCount) }
            let angles = Array(repeating: -3, count: 30) + turn + Array(repeating: 3, count: 20)
            let last = try XCTUnwrap(track(angles.map { Self.turned(by: $0) }).last)
            let expected = Self.turned(by: 3)
            let corners = [(last.topLeft, expected.topLeft), (last.topRight, expected.topRight),
                           (last.bottomRight, expected.bottomRight), (last.bottomLeft, expected.bottomLeft)]
            for (corner, place) in corners {
                // 0.6% of the card's height.
                XCTAssertEqual(corner.x, place.x, accuracy: 0.0036, "turned in \(lookCount) looks")
                XCTAssertEqual(corner.y, place.y, accuracy: 0.0036, "turned in \(lookCount) looks")
            }
        }
    }

    /// In the second recording, the top edge alone was found up to 1.5 degrees apart.
    func testASingleEdgeAtAnotherAngleDoesNotMoveTheOutline() {
        let card = Self.turned(by: 0)
        let tilted = Self.card(corners: [
            CGPoint(x: card.topLeft.x, y: card.topLeft.y - 0.01), card.topRight, card.bottomRight, card.bottomLeft
        ])
        let cards = (0..<60).map { $0.isMultiple(of: 2) ? card : tilted }
        for outline in track(cards) { XCTAssertEqual(outline.topLeft.y, card.topLeft.y, accuracy: 0.0001) }
    }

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

    func testALargerFindThatKeepsComingBackDoesNotHoldTheOutline() {
        let larger = Self.outer.scaled(by: CGFloat(1.25).squareRoot())
        let finds = [Self.outer, larger, larger] + (1...300).map { $0.isMultiple(of: 12) ? larger : Self.outer }
        for (look, outline) in follow(finds).enumerated().dropFirst(30) {
            assertEqual(outline, Self.outer, accuracy: 1, "look \(look)")
        }
    }

    func testLargerFindsFarApartDoNotConfirmEachOther() {
        let larger = Self.outer.scaled(by: CGFloat(1.25).squareRoot())
        let looks: [(TimeInterval, CGRect)] = [(0, Self.outer), (0.1, larger), (1, larger)]
        for outline in follow(looks) { assertEqual(outline, Self.outer, accuracy: 0.01) }
    }

    func testASmallerCardInTheSamePlaceShowsInTime() {
        // Looks until the outline is there: a card that could be an inner frame has to wait for the hold to end.
        for (area, looks) in [(0.8, 24), (0.6, 12)] as [(CGFloat, Int)] {
            let card = Self.outer.scaled(by: area.squareRoot())
            let finds = Array(repeating: Self.outer, count: 60) + Array(repeating: card, count: 30)
            assertEqual(follow(finds)[60 + looks], card, accuracy: 10, "area \(area)")
        }
    }

    func testAMuchLargerCardInTheSamePlaceIsFollowedAtOnce() {
        let card = Self.outer.scaled(by: CGFloat(1.6).squareRoot())
        XCTAssertLessThan(follow([Self.outer, card])[1].minX, Self.outer.minX - 5)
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
        follow(finds.enumerated().map { (TimeInterval($0.offset) / 30, $0.element) })
    }

    /// The same at the given times.
    private func follow(_ looks: [(TimeInterval, CGRect)]) -> [CGRect] {
        let tracker = CardTracker()
        tracker.confirmFrames = 1
        return looks.compactMap { time, box in
            tracker.update(detections: [detection(box, at: time)]).first?.boundingBox
        }
    }

    private func track(_ cards: [DetectedCard]) -> [DetectedCard] {
        let tracker = CardTracker()
        tracker.confirmFrames = 1
        return cards.enumerated().compactMap { look, card in
            let seen = DetectedCard(
                boundingBox: card.boundingBox, topLeft: card.topLeft, topRight: card.topRight,
                bottomRight: card.bottomRight, bottomLeft: card.bottomLeft,
                confidence: 1, timestamp: TimeInterval(look) / 30)
            return tracker.update(detections: [seen]).first
        }
    }

    /// A card in the middle of a camera picture, which is wider than high.
    private static func turned(by degrees: Double) -> DetectedCard {
        let angle = CGFloat(degrees) * .pi / 180
        let half = CGSize(width: 0.215, height: 0.3)
        let signs: [(CGFloat, CGFloat)] = [(-1, 1), (1, 1), (1, -1), (-1, -1)]
        return card(corners: signs.map { horizontal, vertical in
            let x = horizontal * half.width, y = vertical * half.height
            return CGPoint(
                x: 0.5 + (x * cos(angle) - y * sin(angle)) / RectangleFilter.bufferAspectRatio,
                y: 0.5 + x * sin(angle) + y * cos(angle))
        })
    }

    /// Corners from the top left one clockwise.
    private static func card(corners: [CGPoint]) -> DetectedCard {
        let xs = corners.map(\.x), ys = corners.map(\.y)
        let left = xs.min() ?? 0, bottom = ys.min() ?? 0
        return DetectedCard(
            boundingBox: CGRect(x: left, y: bottom, width: (xs.max() ?? 0) - left, height: (ys.max() ?? 0) - bottom),
            topLeft: corners[0], topRight: corners[1], bottomRight: corners[2], bottomLeft: corners[3],
            confidence: 1)
    }

    private func largestDifference(_ one: CGRect, _ other: CGRect) -> CGFloat {
        [one.minX - other.minX, one.maxX - other.maxX, one.minY - other.minY, one.maxY - other.maxY]
            .map(abs).max() ?? 0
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
