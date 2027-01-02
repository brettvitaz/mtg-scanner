import CoreGraphics
import Vision
import XCTest
@testable import MTGScannerKit

/// Cards that lie turned on the table, in the live preview.
final class TurnedCardOutlineTests: XCTestCase {
    private let filter = RectangleFilter()

    private let cardSize = CGSize(width: 252, height: 352)
    private let artSize = CGSize(width: 216, height: 160)
    private let textSize = CGSize(width: 216, height: 112)

    func testATurnedCardGetsAnOutlineAndItsArtDoesNot() {
        for isLandscape in [false, true] {
            for angle in stride(from: -40.0, through: 40, by: 5) {
                let card = turnedOutline(cardSize, by: angle, isLandscape: isLandscape)
                let art = turnedOutline(artSize, above: 64, by: angle, isLandscape: isLandscape)
                let text = turnedOutline(textSize, above: -90, by: angle, isLandscape: isLandscape)
                let message = "\(angle) degrees, landscape \(isLandscape)"

                if abs(angle) <= 15 {
                    XCTAssertTrue(filter.filter([art, text], isLandscape: isLandscape).isEmpty, message)
                }
                let found = filter.filter([art, text, card], isLandscape: isLandscape)
                XCTAssertEqual(found.count, 1, message)
                XCTAssertTrue(found.first === card, message)
            }
        }
    }

    /// The corners are from a photo with the phone leaning back.
    func testACardTurnedByThirtyDegreesAndSeenAtAnAngleGetsAnOutline() {
        let card = outline([(541, 563), (716, 660), (567, 889), (386, 771)], ofPhotoWithHeight: 1400)
        XCTAssertEqual(filter.filter([card], isLandscape: false).count, 1)
    }

    /// On its own, such an outline can also be the art of an upright card.
    func testACardLyingAcrossThePhoneNeedsASign() {
        for isLandscape in [false, true] {
            for angle in [75.0, 80, 90, 100, 105] {
                let card = turnedOutline(cardSize, by: angle, isLandscape: isLandscape)
                let art = turnedOutline(artSize, above: 64, by: angle, isLandscape: isLandscape)
                let message = "\(angle) degrees, landscape \(isLandscape)"

                XCTAssertTrue(filter.filter([card], isLandscape: isLandscape).isEmpty, message)
                let seenByModel = filter.filter([card], isLandscape: isLandscape, modelCards: [card.boundingBox])
                XCTAssertEqual(seenByModel.count, 1, message)
                let withArt = filter.filter([art, card], isLandscape: isLandscape)
                XCTAssertEqual(withArt.count, 1, message)
                XCTAssertTrue(withArt.first === card, message)
            }
        }
    }

    /// The model misses many of these.
    func testACardLyingAskewNeedsNoSign() {
        for isLandscape in [false, true] {
            for angle in [-70.0, -50, 50, 60, 70, 120] {
                let card = turnedOutline(cardSize, by: angle, isLandscape: isLandscape)
                XCTAssertEqual(
                    filter.filter([card], isLandscape: isLandscape).count, 1,
                    "\(angle) degrees, landscape \(isLandscape)")
            }
        }
    }

    /// Vision often finds cards that lie 3 mm apart as one outline, and only one of them by itself, a little too small.
    func testTwoCardsSideBySideDoNotGetOneOutline() {
        let pair = CGSize(width: cardSize.width * 2 + 12, height: cardSize.height)
        for isLandscape in [false, true] {
            for angle in stride(from: -40.0, through: 40, by: 10) {
                for size in [cardSize, CGSize(width: cardSize.width * 0.96, height: cardSize.height * 0.88)] {
                    let both = turnedOutline(pair, by: angle, isLandscape: isLandscape)
                    let first = turnedOutline(
                        size, aside: -(cardSize.width + 12) / 2, by: angle, isLandscape: isLandscape)
                    let message = "\(angle) degrees, landscape \(isLandscape), width \(size.width)"

                    let found = filter.filter([both, first], isLandscape: isLandscape)

                    XCTAssertEqual(found.count, 1, message)
                    XCTAssertTrue(found.first === first, message)
                }
            }
        }
    }

    /// Vision's find of the art and the name together fills nearly half of the card.
    func testACardIsNoPairBecauseOfItsArtAndName() {
        let artAndName = CGSize(width: cardSize.width * 0.83, height: cardSize.height * 0.47)
        for isLandscape in [false, true] {
            for angle in [60.0, 70, 90] {
                let card = turnedOutline(cardSize, by: angle, isLandscape: isLandscape)
                let inside = turnedOutline(
                    artAndName, above: cardSize.height * 0.23, by: angle, isLandscape: isLandscape)
                let art = turnedOutline(artSize, above: 64, by: angle, isLandscape: isLandscape)

                let found = filter.filter([inside, art, card], isLandscape: isLandscape)

                XCTAssertTrue(found.first === card, "\(angle) degrees, landscape \(isLandscape)")
                XCTAssertEqual(found.count, 1, "\(angle) degrees, landscape \(isLandscape)")
            }
        }
    }

    /// At 1 mm apart, Vision often finds neither card, but their art or text boxes.
    func testArtShowsThatAnOutlineIsAroundTwoCards() {
        let pair = CGSize(width: cardSize.width * 2 + 4, height: cardSize.height)
        for isLandscape in [false, true] {
            for angle in stride(from: -40.0, through: 40, by: 10) {
                for (size, above) in [(artSize, 64), (textSize, -90)] as [(CGSize, CGFloat)] {
                    let both = turnedOutline(pair, by: angle, isLandscape: isLandscape)
                    let inside = turnedOutline(
                        size, above: above, aside: cardSize.width / 2 + 2, by: angle, isLandscape: isLandscape)

                    let found = filter.filter([both, inside], isLandscape: isLandscape)

                    XCTAssertFalse(found.contains { $0 === both }, "\(angle) degrees, landscape \(isLandscape)")
                }
            }
        }
    }

    func testArtGetsNoOutlineWhenOnlyTheCardModelSeesTheCard() {
        for isLandscape in [false, true] {
            for angle in [50.0, 70, 90] {
                let box = turnedOutline(cardSize, by: angle, isLandscape: isLandscape).boundingBox
                let art = turnedOutline(artSize, above: 64, by: angle, isLandscape: isLandscape)
                let message = "\(angle) degrees, landscape \(isLandscape)"

                XCTAssertEqual(filter.filter([art], isLandscape: isLandscape).count, 1, message)
                let result = filter.filterResult([art], isLandscape: isLandscape, modelCards: [box])
                XCTAssertTrue(result.observations.isEmpty, message)
                XCTAssertTrue(result.needsCardModel, "The model has to look again in case the card is gone, \(message)")
            }
        }
    }

    func testACardStaysWhenTheCardModelSeesThePageAroundIt() {
        let page = CGSize(width: 440, height: 600)
        for isLandscape in [false, true] {
            let box = turnedOutline(page, by: 0, isLandscape: isLandscape).boundingBox
            let card = turnedOutline(cardSize, by: 0, isLandscape: isLandscape)
            XCTAssertEqual(filter.filter([card], isLandscape: isLandscape, modelCards: [box]).count, 1)
        }
    }

    func testTheWidthLimitsAreTheSameHoweverThePhoneIsHeld() {
        let limits = RectangleFilter.scanWidthsPerHeight
        for isLandscape in [false, true] {
            for (width, isCard) in [
                (limits.lowerBound - 0.01, false), (limits.lowerBound + 0.01, true),
                (limits.upperBound - 0.01, true), (limits.upperBound + 0.01, false)
            ] {
                let outline = turnedOutline(CGSize(width: width * 300, height: 300), by: 0, isLandscape: isLandscape)
                XCTAssertEqual(
                    filter.filter([outline], isLandscape: isLandscape).count, isCard ? 1 : 0,
                    "width \(width), landscape \(isLandscape)")
            }
        }
    }

    /// The engine passes what the card model saw on to the filter.
    func testACardLyingAcrossThePhoneShowsInThePreviewOnceTheCardModelSawIt() throws {
        let card = CGRect(x: 700, y: 200, width: 430, height: 600)
        let frame = try LiveFrame.make(showing: [card])
        let box = CGRect(
            x: card.minX / 1920, y: 1 - card.maxY / 1080, width: card.width / 1920, height: card.height / 1080)
        for (modelCards, count) in [([], 0), ([box], 1)] {
            let engine = CardDetectionEngine()
            var state = CardDetectionEngine.ScanYOLOValidationState()
            state.storeRefresh(boxes: modelCards, timestamp: 0, generation: state.generation)
            engine.setScanYOLOValidationStateForTesting(state)
            let feed = FrameFeed(engine: engine)

            var outlines: [DetectedCard] = []
            for _ in 0..<12 { outlines = try feed.outlines(of: frame) }

            XCTAssertEqual(outlines.count, count)
        }
    }

    // MARK: - Helpers

    /// A rectangle turned on the table and seen from straight above, in the middle of the frame. Sizes are in pixels
    /// as the user sees them. `above` and `aside` move it before the turn.
    private func turnedOutline(
        _ size: CGSize, above: CGFloat = 0, aside: CGFloat = 0, by degrees: Double, isLandscape: Bool
    ) -> VNRectangleObservation {
        let angle = CGFloat(degrees) * .pi / 180
        let corners = [(-1, 1), (1, 1), (1, -1), (-1, -1)].map { (horizontal: CGFloat, vertical: CGFloat) in
            let x = horizontal * size.width / 2 + aside, y = vertical * size.height / 2 + above
            let right = x * cos(angle) - y * sin(angle), up = x * sin(angle) + y * cos(angle)
            // Held upright, the phone sees the table a quarter turn from how it looks on the screen.
            return isLandscape ? CGPoint(x: 0.5 + right / 1920, y: 0.5 + up / 1080)
                : CGPoint(x: 0.5 - up / 1920, y: 0.5 + right / 1080)
        }
        return makeObservation(corners: corners)
    }

    /// Corners in an upright 9:16 photo, from the top left.
    private func outline(
        _ corners: [(x: CGFloat, y: CGFloat)], ofPhotoWithHeight height: CGFloat
    ) -> VNRectangleObservation {
        makeObservation(corners: corners.map {
            CGPoint(x: $0.y / height, y: $0.x / (height / RectangleFilter.bufferAspectRatio))
        })
    }

    /// Corners from the top left one clockwise, in Vision's coordinates.
    private func makeObservation(corners: [CGPoint]) -> VNRectangleObservation {
        let xs = corners.map(\.x), ys = corners.map(\.y)
        let left = xs.min() ?? 0, bottom = ys.min() ?? 0
        let observation = makeRectangleObservation(
            box: CGRect(x: left, y: bottom, width: (xs.max() ?? 0) - left, height: (ys.max() ?? 0) - bottom),
            confidence: 0.9)
        for (corner, key) in zip(corners, ["topLeft", "topRight", "bottomRight", "bottomLeft"]) {
            observation.setValue(corner, forKey: key)
        }
        return observation
    }
}
