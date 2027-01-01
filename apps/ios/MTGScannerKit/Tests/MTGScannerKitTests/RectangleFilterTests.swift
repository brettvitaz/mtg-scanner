import XCTest
import Vision
@testable import MTGScannerKit

final class RectangleFilterTests: XCTestCase {

    private let filter = RectangleFilter()

    // MARK: - Aspect ratio — portrait device (isLandscape: false)

    func testFilterAcceptsExactCardAspectRatio() {
        let ratio = RectangleFilter.targetAspectRatio
        let height: CGFloat = 0.4
        let width = height * ratio
        let obs = makeObservation(box: CGRect(x: 0.1, y: 0.1, width: width, height: height), confidence: 0.9)
        let result = filter.filter([obs], isLandscape: false)
        XCTAssertEqual(result.count, 1)
    }

    func testFilterRejectsTooNarrowAspectRatio() {
        // A very narrow rectangle (like a pencil) should be rejected.
        let obs = makeObservation(box: CGRect(x: 0.1, y: 0.1, width: 0.05, height: 0.4), confidence: 0.9)
        let result = filter.filter([obs], isLandscape: false)
        XCTAssertEqual(result.count, 0)
    }

    func testFilterRejectsTooSquareAspectRatio() {
        // A nearly-square rectangle should be rejected.
        let obs = makeObservation(box: CGRect(x: 0.1, y: 0.1, width: 0.4, height: 0.42), confidence: 0.9)
        let result = filter.filter([obs], isLandscape: false)
        XCTAssertEqual(result.count, 0)
    }

    func testFilterRejectsLowConfidence() {
        let ratio = RectangleFilter.targetAspectRatio
        let height: CGFloat = 0.4
        let width = height * ratio
        let obs = makeObservation(box: CGRect(x: 0.1, y: 0.1, width: width, height: height), confidence: 0.1)
        let result = filter.filter([obs], isLandscape: false)
        XCTAssertEqual(result.count, 0)
    }

    func testFilterAcceptsAtMinimumConfidence() {
        let ratio = RectangleFilter.targetAspectRatio
        let height: CGFloat = 0.4
        let width = height * ratio
        let obs = makeObservation(
            box: CGRect(x: 0.1, y: 0.1, width: width, height: height),
            confidence: RectangleFilter.minConfidence
        )
        let result = filter.filter([obs], isLandscape: false)
        XCTAssertEqual(result.count, 1)
    }

    func testFilterAcceptsLandscapeCardAspectRatioInPortraitMode() {
        // Portrait device: card lying flat (landscape in buffer, short/long ≈ 0.716) — accepted.
        let ratio = RectangleFilter.targetAspectRatio
        let width: CGFloat = 0.4
        let height = width * ratio  // height < width → landscape bounding box
        let obs = makeObservation(box: CGRect(x: 0.1, y: 0.1, width: width, height: height), confidence: 0.9)
        let result = filter.filter([obs], isLandscape: false)
        XCTAssertEqual(result.count, 1)
    }

    func testFilterAcceptsAtLowerToleranceBound() {
        // Use a value just inside the lower bound to avoid floating-point boundary fragility.
        let lower = RectangleFilter.targetAspectRatio * (1 - RectangleFilter.scanAspectRatioTolerance)
        let height: CGFloat = 0.4
        let width = height * (lower + 0.005)
        let obs = makeObservation(box: CGRect(x: 0.1, y: 0.1, width: width, height: height), confidence: 0.9)
        let result = filter.filter([obs], isLandscape: false)
        XCTAssertEqual(result.count, 1)
    }

    func testFilterRejectsBelowLowerToleranceBound() {
        let lower = RectangleFilter.targetAspectRatio * (1 - RectangleFilter.scanAspectRatioTolerance)
        let height: CGFloat = 0.4
        let width = height * (lower - 0.01)
        let obs = makeObservation(box: CGRect(x: 0.1, y: 0.1, width: width, height: height), confidence: 0.9)
        let result = filter.filter([obs], isLandscape: false)
        XCTAssertEqual(result.count, 0)
    }

    func testFilterAcceptsAtUpperToleranceBound() {
        // Use a value just inside the upper bound to avoid floating-point boundary fragility.
        let upper = RectangleFilter.targetAspectRatio * (1 + RectangleFilter.scanAspectRatioTolerance)
        let height: CGFloat = 0.4
        let width = height * (upper - 0.005)
        let obs = makeObservation(box: CGRect(x: 0.1, y: 0.1, width: width, height: height), confidence: 0.9)
        let result = filter.filter([obs], isLandscape: false)
        XCTAssertEqual(result.count, 1)
    }

    func testFilterRejectsAboveUpperToleranceBound() {
        let upper = RectangleFilter.targetAspectRatio * (1 + RectangleFilter.scanAspectRatioTolerance)
        let height: CGFloat = 0.4
        let width = height * (upper + 0.01)
        let obs = makeObservation(box: CGRect(x: 0.1, y: 0.1, width: width, height: height), confidence: 0.9)
        let result = filter.filter([obs], isLandscape: false)
        XCTAssertEqual(result.count, 0)
    }

    // MARK: - Aspect ratio — landscape device (isLandscape: true)

    func testFilterAcceptsPortraitCardInLandscapeBuffer() {
        // Landscape device: card upright has its long axis vertical in the 1920×1080 buffer.
        // Normalized ratio = targetAspectRatio × (1080/1920) ≈ 0.402 because Vision compresses
        // x-distances by 9/16. isLandscape: true activates the portrait-in-buffer band.
        let height: CGFloat = 0.4
        let width = height * RectangleFilter.portraitInBufferRatio
        let obs = makeObservation(box: CGRect(x: 0.1, y: 0.1, width: width, height: height), confidence: 0.9)
        let result = filter.filter([obs], isLandscape: true)
        XCTAssertEqual(result.count, 1)
    }

    func testFilterRejectsHorizontalCardInLandscapeMode() {
        // Landscape device: card lying flat (landscape-in-buffer, ratio ≈ 0.716) must be rejected
        // so only upright cards are detected when the device is landscape.
        let ratio = RectangleFilter.targetAspectRatio
        let height: CGFloat = 0.4
        let width = height * ratio
        let obs = makeObservation(box: CGRect(x: 0.1, y: 0.1, width: width, height: height), confidence: 0.9)
        let result = filter.filter([obs], isLandscape: true)
        XCTAssertEqual(result.count, 0)
    }

    // MARK: - Rotated card

    func testFilterAcceptsRotatedCardWithDistortedBoundingBox() {
        // A card rotated ~45° has an AABB that doesn't reflect the true card ratio,
        // but the corner-based edge lengths should still produce the correct ratio.
        // Simulate a card with short=0.2, long=0.28 (ratio ≈ 0.714) rotated 30°.
        let shortSide: CGFloat = 0.2
        let longSide: CGFloat = 0.28
        let angle: CGFloat = .pi / 6  // 30 degrees
        let cx: CGFloat = 0.5, cy: CGFloat = 0.5

        let hw = shortSide / 2, hh = longSide / 2
        let cosA = cos(angle), sinA = sin(angle)
        func rotate(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: cx + x * cosA - y * sinA, y: cy + x * sinA + y * cosA)
        }
        let tl = rotate(-hw, hh)
        let tr = rotate(hw, hh)
        let br = rotate(hw, -hh)
        let bl = rotate(-hw, -hh)

        let minX = min(tl.x, tr.x, br.x, bl.x)
        let minY = min(tl.y, tr.y, br.y, bl.y)
        let maxX = max(tl.x, tr.x, br.x, bl.x)
        let maxY = max(tl.y, tr.y, br.y, bl.y)
        let box = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)

        let obs = VNRectangleObservation()
        obs.setValue(box, forKey: "boundingBox")
        obs.setValue(Float(0.9), forKey: "confidence")
        obs.setValue(tl, forKey: "topLeft")
        obs.setValue(tr, forKey: "topRight")
        obs.setValue(br, forKey: "bottomRight")
        obs.setValue(bl, forKey: "bottomLeft")

        let result = filter.filter([obs], isLandscape: false)
        XCTAssertEqual(result.count, 1)
    }

    func testFilterAcceptsPerspectiveDistortedCardNearPortraitLowerBound() {
        let obs = VNRectangleObservation()
        obs.setValue(CGRect(x: 0.210, y: 0.664, width: 0.132, height: 0.317), forKey: "boundingBox")
        obs.setValue(Float(1.0), forKey: "confidence")
        obs.setValue(CGPoint(x: 0.210, y: 0.929), forKey: "topLeft")
        obs.setValue(CGPoint(x: 0.324, y: 0.981), forKey: "topRight")
        obs.setValue(CGPoint(x: 0.342, y: 0.730), forKey: "bottomRight")
        obs.setValue(CGPoint(x: 0.220, y: 0.664), forKey: "bottomLeft")

        let result = filter.filter([obs], isLandscape: false)

        XCTAssertEqual(result.count, 1)
    }

    func testScanFilterSuppressesContainedInnerObservation() {
        let outer = makeObservation(
            box: CGRect(x: 0.1, y: 0.1, width: 0.30, height: 0.42),
            confidence: 0.8
        )
        let inner = makeObservation(
            box: CGRect(x: 0.15, y: 0.17, width: 0.20, height: 0.28),
            confidence: 0.9
        )

        let result = filter.filter([inner, outer], isLandscape: false)

        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(result.first === outer)
    }

    /// A card lying across the phone, 0.12 of the frame wide, in both ways the phone can be held.
    private let turnedCards = [
        (isLandscape: false, card: CGRect(x: 0.2, y: 0.2, width: 0.12, height: 0.298)),
        (isLandscape: true, card: CGRect(x: 0.2, y: 0.2, width: 0.12, height: 0.153))
    ]

    func testPartsOfACardLyingAcrossThePhoneGetNoOutline() {
        for (isLandscape, card) in turnedCards {
            // The art spans most of the card's short side and less than half of its long side.
            let isTall = !isLandscape
            let size = isTall ? CGSize(width: card.width * 0.84, height: card.height * 0.44)
                : CGSize(width: card.width * 0.44, height: card.height * 0.84)
            let art = makeObservation(
                box: CGRect(origin: CGPoint(x: card.minX + 0.005, y: card.minY + 0.01), size: size), confidence: 0.9)
            XCTAssertEqual(filter.filter([art], isLandscape: isLandscape).count, 1, "The art alone looks like a card")

            let found = filter.filter([makeObservation(box: card, confidence: 0.9), art], isLandscape: isLandscape)

            XCTAssertTrue(found.isEmpty, "landscape \(isLandscape)")
        }
    }

    func testCardsInsideATurnedOutlineStay() {
        // Two cards side by side, and one card on a mat, whose outline looks like a turned card.
        let pair = CGRect(x: 0.2, y: 0.2, width: 0.12, height: 0.298)
        let first = CGRect(x: 0.2, y: 0.2, width: 0.12, height: 0.145)
        let mat = CGRect(x: 0.5, y: 0.2, width: 0.24, height: 0.596)
        let onMat = CGRect(x: 0.55, y: 0.3, width: 0.12, height: 0.151)

        for (outline, card) in [(pair, first), (mat, onMat)] {
            let observations = [outline, card].map { makeObservation(box: $0, confidence: 0.9) }

            XCTAssertEqual(filter.filter(observations, isLandscape: false).map(\.boundingBox), [card])
        }
    }

    func testAPairStaysWhenVisionDrawsItsCardsTooSmall() {
        // Found in a drawn frame: each card covers only 0.39 of the outline around both.
        let boxes = [
            CGRect(x: 192, y: 194, width: 263, height: 385),
            CGRect(x: 205, y: 206, width: 238, height: 167),
            CGRect(x: 205, y: 396, width: 238, height: 167)
        ].map { CGRect(x: $0.minX / 1920, y: $0.minY / 1080, width: $0.width / 1920, height: $0.height / 1080) }

        let found = filter.filter(boxes.map { makeObservation(box: $0, confidence: 0.9) }, isLandscape: false)

        XCTAssertEqual(Set(found.map(\.boundingBox.origin.y)), Set(boxes[1...].map(\.origin.y)))
    }

    func testArtAndTextBoxOfATurnedCardAreNoPair() {
        let card = CGRect(x: 0.2, y: 0.2, width: 0.12, height: 0.298)
        let art = CGRect(x: 0.21, y: 0.21, width: card.width * 0.84, height: card.height * 0.44)
        let textBox = CGRect(x: 0.21, y: 0.37, width: card.width * 0.84, height: card.height * 0.31)

        let found = filter.filter(
            [card, art, textBox].map { makeObservation(box: $0, confidence: 0.9) }, isLandscape: false)

        XCTAssertTrue(found.isEmpty)
    }

    func testARowOfThreeCardsIsNoTurnedCard() {
        let cards = (0..<3).map { CGRect(x: 200 + CGFloat($0) * 190, y: 200, width: 180, height: 251) }
        for isLandscape in [false, true] {
            // Held upright, the phone sees the row a quarter turn from how it looks on the screen.
            let row = (isLandscape ? cards : cards.map {
                CGRect(x: $0.minY, y: $0.minX, width: $0.height, height: $0.width)
            }).map {
                CGRect(x: $0.minX / 1920, y: $0.minY / 1080, width: $0.width / 1920, height: $0.height / 1080)
            }
            let outline = row.reduce(row[0]) { $0.union($1) }

            let found = filter.filter(
                ([outline] + row).map { makeObservation(box: $0, confidence: 0.9) }, isLandscape: isLandscape)

            XCTAssertEqual(Set(found.map(\.boundingBox.origin.x)), Set(row.map(\.origin.x)), "landscape \(isLandscape)")
            XCTAssertEqual(found.count, 3, "landscape \(isLandscape)")
        }
    }

    func testFilterSortsInTopLeftReadingOrder() {
        let bottomLeft = makeObservation(
            box: CGRect(x: 0.10, y: 0.10, width: 0.28, height: 0.40),
            confidence: 0.9
        )
        let topLeft = makeObservation(
            box: CGRect(x: 0.10, y: 0.55, width: 0.28, height: 0.40),
            confidence: 0.8
        )

        let result = filter.filter([bottomLeft, topLeft], isLandscape: false)

        XCTAssertEqual(result.count, 2)
        XCTAssertTrue(result[0] === topLeft)
        XCTAssertTrue(result[1] === bottomLeft)
    }

    func testFilterRejectsTallAggregateBoxUnderPortraitTolerance() {
        let obs = VNRectangleObservation()
        obs.setValue(CGRect(x: 0.475, y: 0.434, width: 0.163, height: 0.451), forKey: "boundingBox")
        obs.setValue(Float(1.0), forKey: "confidence")
        obs.setValue(CGPoint(x: 0.475, y: 0.838), forKey: "topLeft")
        obs.setValue(CGPoint(x: 0.633, y: 0.885), forKey: "topRight")
        obs.setValue(CGPoint(x: 0.638, y: 0.434), forKey: "bottomRight")
        obs.setValue(CGPoint(x: 0.480, y: 0.436), forKey: "bottomLeft")

        let result = filter.filter([obs], isLandscape: false)

        XCTAssertTrue(result.isEmpty)
    }

    // MARK: - Helpers

    /// Creates a VNRectangleObservation with axis-aligned corners matching the bounding box.
    private func makeObservation(box: CGRect, confidence: Float) -> VNRectangleObservation {
        makeRectangleObservation(box: box, confidence: confidence)
    }
}
