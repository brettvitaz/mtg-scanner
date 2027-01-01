import XCTest
@testable import MTGScannerKit

final class MultiCardSearchTests: XCTestCase {
    private typealias Candidate = MultiCardSearch.Candidate
    private let photo = CGSize(width: 1000, height: 1400)

    // MARK: - Tiles

    func testRegionsCoverThePhotoWithOverlappingSquares() {
        let regions = MultiCardSearch.regions(for: photo, shortSide: 1000)

        XCTAssertEqual(regions.first, CGRect(origin: .zero, size: photo))
        let tiles = regions.dropFirst()
        XCTAssertTrue(tiles.allSatisfy { $0.width == $0.height })
        XCTAssertTrue(tiles.contains(CGRect(x: 0, y: 400, width: 1000, height: 1000)))
        XCTAssertTrue(tiles.contains(CGRect(x: 400, y: 800, width: 600, height: 600)))
        // Every card up to half a small tile long is whole in some small tile.
        for x in stride(from: 0, through: 700, by: 50) {
            for y in stride(from: 0, through: 1100, by: 50) {
                let card = CGRect(x: x, y: y, width: 214, height: 300)
                XCTAssertTrue(tiles.contains { $0.width == 600 && $0.contains(card) }, "\(card)")
            }
        }
    }

    func testCandidatesMapToPhotoAndDropCardsCutByTile() {
        let tile = CGRect(x: 400, y: 0, width: 600, height: 600)
        let whole = CardBoundingBox(rect: CGRect(x: 0.2, y: 0, width: 0.3, height: 0.4), confidence: 0.9)
        let cut = CardBoundingBox(rect: CGRect(x: 0, y: 0.5, width: 0.3, height: 0.4), confidence: 0.9)

        let found = MultiCardSearch.candidates(boxes: [whole, cut], in: tile, photo: photo)

        // The first box touches the photo's own top edge, which doesn't count as a cut by the tile.
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found[0].rect.minX, 520, accuracy: 0.01)
        XCTAssertEqual(found[0].rect.maxY, 240, accuracy: 0.01)
    }

    func testCloseUpStaysInsidePhoto() {
        let region = MultiCardSearch.closeUp(
            of: CGRect(x: 850, y: 1150, width: 143, height: 200), scale: 1.8, photo: photo
        )

        XCTAssertEqual(region, CGRect(x: 640, y: 1040, width: 360, height: 360))
    }

    func testCloseUpKeepsWholeCardThatNearlyFillsPhoto() {
        let card = CGRect(x: 50, y: 60, width: 900, height: 1260)

        XCTAssertTrue(MultiCardSearch.closeUp(of: card, scale: 1.4, photo: photo).contains(card))
    }

    // MARK: - Choosing boxes

    func testSelectKeepsNeighborsAndDropsBoxSpanningTwoCards() {
        let left = CGRect(x: 100, y: 100, width: 250, height: 350)
        let right = CGRect(x: 360, y: 100, width: 250, height: 350)
        let both = left.union(right)
        let candidates = [left, left, right, right].map { Candidate(rect: $0, confidence: 0.8) }
            + [Candidate(rect: both, confidence: 0.95)]

        let kept = MultiCardSearch.select(candidates) { _ in true }.map(\.rect)

        XCTAssertEqual(Set(kept.map(\.minX)), [100, 360])
        XCTAssertEqual(kept.count, 2)
    }

    func testSelectDropsCardsCutOffByPhotoEdgeUnlessNothingElseWasFound() {
        let whole = Candidate(rect: CGRect(x: 300, y: 300, width: 250, height: 350), confidence: 0.8)
        let partial = Candidate(rect: CGRect(x: 0, y: 300, width: 180, height: 350), confidence: 0.9)
        let isInside: (CGRect) -> Bool = { $0.minX > 10 }

        XCTAssertEqual(MultiCardSearch.select([whole, partial], isInside: isInside).map(\.rect), [whole.rect])
        XCTAssertEqual(MultiCardSearch.select([partial], isInside: isInside).map(\.rect), [partial.rect])
    }

    func testConfirmsNeedsConfidentMatchingBox() {
        let box = CGRect(x: 100, y: 100, width: 250, height: 350)
        let shifted = box.offsetBy(dx: 60, dy: 0)

        XCTAssertTrue(MultiCardSearch.confirms([Candidate(rect: box, confidence: 0.7)], box: box, confidence: 0.6))
        XCTAssertFalse(MultiCardSearch.confirms([Candidate(rect: box, confidence: 0.7)], box: box, confidence: 0.8))
        XCTAssertFalse(MultiCardSearch.confirms([Candidate(rect: shifted, confidence: 0.9)], box: box, confidence: 0.6))
    }

    func testConfirmsPartlyCoveredCardOnlyWhenTheCloseUpIsSure() {
        let box = CGRect(x: 100, y: 100, width: 250, height: 350)
        // The close-up shows only the part that no other card covers.
        let visible = CGRect(x: 100, y: 100, width: 200, height: 350)

        XCTAssertTrue(MultiCardSearch.confirms([Candidate(rect: visible, confidence: 0.85)], box: box, confidence: 0.6))
        XCTAssertFalse(MultiCardSearch.confirms([Candidate(rect: visible, confidence: 0.7)], box: box, confidence: 0.6))
        XCTAssertFalse(MultiCardSearch.confirms([Candidate(rect: visible, confidence: 0.9)], box: box, confidence: 0.8))
    }

    func testDroppingOddSizesNeedsThreeCards() {
        let card = CGRect(x: 0, y: 0, width: 250, height: 350)
        let sticker = CGRect(x: 600, y: 0, width: 100, height: 140)

        XCTAssertEqual(MultiCardSearch.droppingOddSizes([card, card, sticker]) { _ in false }, [card, card])
        XCTAssertEqual(MultiCardSearch.droppingOddSizes([card, sticker]) { _ in false }, [card, sticker])
    }

    func testSureCardStaysWhenItIsLargerButNotWhenItIsSmaller() {
        let card = CGRect(x: 0, y: 0, width: 250, height: 350)
        let closer = CGRect(x: 600, y: 0, width: 425, height: 595)
        let sticker = CGRect(x: 600, y: 0, width: 100, height: 140)

        XCTAssertEqual(MultiCardSearch.droppingOddSizes([card, card, closer]) { _ in true }, [card, card, closer])
        XCTAssertEqual(MultiCardSearch.droppingOddSizes([card, card, sticker]) { _ in true }, [card, card])
    }

    func testLargerMeansMoreThanTwiceTheTypicalCard() {
        XCTAssertTrue(MultiCardSearch.isLarger(210, than: [90, 100, 110]))
        XCTAssertFalse(MultiCardSearch.isLarger(190, than: [90, 100, 110]))
        XCTAssertFalse(MultiCardSearch.isLarger(190, than: []))
    }

    func testAsLargeMeansNoHalfOfASplitCard() {
        XCTAssertTrue(MultiCardSearch.isAsLarge(90, as: [90, 100, 110]))
        XCTAssertFalse(MultiCardSearch.isAsLarge(80, as: [90, 100, 110]))
        XCTAssertFalse(MultiCardSearch.isAsLarge(90, as: []))
    }

    func testLargerThanSameSizeComparesWithTheLargestCard() {
        XCTAssertTrue(MultiCardSearch.isLargerThanSameSize(140, as: [50, 50, 100]))
        XCTAssertFalse(MultiCardSearch.isLargerThanSameSize(130, as: [50, 50, 100]))
        XCTAssertFalse(MultiCardSearch.isLargerThanSameSize(130, as: []))
    }

    func testSameSizeAllowsOnlySmallDifferences() {
        let card = CGRect(x: 0, y: 0, width: 250, height: 350)

        XCTAssertTrue(MultiCardSearch.isSameSize(card.insetBy(dx: 10, dy: 14), as: [card, card, card]))
        XCTAssertFalse(MultiCardSearch.isSameSize(card.insetBy(dx: 25, dy: 35), as: [card, card, card]))
        XCTAssertFalse(MultiCardSearch.isSameSize(card, as: [card, card]), "Two may be halves of one split card")
    }

    func testReadingOrderToleratesUnevenRows() {
        let size = CGSize(width: 250, height: 350)
        let topLeft = CGRect(origin: CGPoint(x: 0, y: 40), size: size)
        let topRight = CGRect(origin: CGPoint(x: 300, y: 0), size: size)
        let bottomLeft = CGRect(origin: CGPoint(x: 10, y: 420), size: size)

        XCTAssertEqual(
            MultiCardSearch.readingOrder([bottomLeft, topRight, topLeft]), [topLeft, topRight, bottomLeft]
        )
    }

    func testPageStandsTheWayMostCardsDo() {
        XCTAssertEqual(MultiCardSearch.commonTurn([90, 0, 3, 0]), 0)
        XCTAssertEqual(MultiCardSearch.commonTurn([180, -180, 0]), 180)
        XCTAssertEqual(MultiCardSearch.commonTurn([355, 0, 90]), 355)
        XCTAssertEqual(MultiCardSearch.commonTurn([]), 0)
    }

    // MARK: - Split cards

    func testSplitCardIsTwiceItsHalf() {
        let half = CGRect(x: 100, y: 100, width: 250, height: 175)
        let whole = CGRect(x: 100, y: 100, width: 250, height: 350)

        XCTAssertTrue(MultiCardSearch.isSplitCard(whole, withHalf: half))
        XCTAssertTrue(MultiCardSearch.splitCardRegion(around: half).contains(whole))
        XCTAssertFalse(MultiCardSearch.isSplitCard(half, withHalf: half))
        XCTAssertFalse(MultiCardSearch.isSplitCard(whole.offsetBy(dx: 0, dy: 175), withHalf: half))
        XCTAssertTrue(MultiCardSearch.isHalfArea(0.5, among: [1, 1, 1.1]))
        XCTAssertFalse(MultiCardSearch.isHalfArea(1, among: [1, 1, 1.1]))
    }

    func testCardsSideBySideAreNoSplitCard() {
        let card = CGRect(x: 100, y: 100, width: 250, height: 350)
        // An outline of two binder pockets also takes in the gap and the margin.
        let pockets = CGRect(x: 80, y: 74, width: 578, height: 402)

        XCTAssertFalse(MultiCardSearch.isSplitCard(pockets, withHalf: card))
    }
}
