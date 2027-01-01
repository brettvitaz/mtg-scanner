import CoreVideo
import UIKit
import XCTest
@testable import MTGScannerKit

final class LiveRectangleSearchTests: XCTestCase {
    private let frame = LiveFrame.size

    func testABinderPageAtNormalZoomShowsEveryCard() throws {
        // Cards of this size are about 11% of the frame's shorter side.
        let cards = page(cardSize: CGSize(width: 168, height: 120), spacing: 24)
        let buffer = try LiveFrame.make(showing: cards)
        var search = LiveRectangleSearch()

        let found = outlines(after: LiveRectangleSearch.parts.count, framesOf: buffer, in: &search)

        for card in cards { XCTAssertTrue(found.contains { matches($0, card) }, "missed \(card)") }
        XCTAssertEqual(found.count, cards.count)
    }

    /// The search of the whole picture often misses a card of this size, so a closer look has to show all of it.
    func testACardFitsInOnePartWhereverItLies() {
        let card = CGSize(width: 380 / frame.width, height: 280 / frame.height)
        for x in stride(from: 0, through: 1 - card.width, by: 0.01) {
            for y in stride(from: 0, through: 1 - card.height, by: 0.01) {
                let place = CGRect(origin: CGPoint(x: x, y: y), size: card)
                XCTAssertTrue(LiveRectangleSearch.parts.contains { $0.contains(place) }, "\(place)")
            }
        }
    }

    func testALargeCardShowsInTheFirstFrame() throws {
        let card = CGRect(x: 610, y: 290, width: 700, height: 500)
        let buffer = try LiveFrame.make(showing: [card])
        var search = LiveRectangleSearch()

        let found = outlines(after: 1, framesOf: buffer, in: &search)

        XCTAssertEqual(found.count, 1)
        XCTAssertTrue(found.contains { matches($0, card) })
    }

    func testCardsTakenAwayDisappearOnceEveryPartHadItsTurn() throws {
        let buffer = try LiveFrame.make(showing: page(cardSize: CGSize(width: 168, height: 120), spacing: 24))
        let empty = try LiveFrame.make(showing: [])
        var search = LiveRectangleSearch()
        XCTAssertFalse(outlines(after: LiveRectangleSearch.parts.count, framesOf: buffer, in: &search).isEmpty)

        XCTAssertTrue(outlines(after: LiveRectangleSearch.parts.count, framesOf: empty, in: &search).isEmpty)
    }

    func testSmallCardsKeepTheirOutlinesThroughAMissedLook() throws {
        let page = try LiveFrame.make(showing: page(cardSize: CGSize(width: 168, height: 120), spacing: 24))
        let empty = try LiveFrame.make(showing: [])
        let feed = FrameFeed(engine: CardDetectionEngine())
        for _ in 0..<20 { _ = try feed.outlines(of: page) }

        // One round until each part's finds are replaced, and another until its next turn.
        let twoRounds = LiveRectangleSearch.parts.count * 2
        var counts = try (0..<twoRounds).map { _ in try feed.outlines(of: empty).count }
        XCTAssertEqual(counts, Array(repeating: 9, count: twoRounds))

        counts = try (0..<twoRounds).map { _ in try feed.outlines(of: empty).count }
        XCTAssertEqual(counts.last, 0, "Outlines of cards that are gone must go too: \(counts)")
    }

    func testARealBinderPageKeepsItsOutlinesInAShakyHand() throws {
        let page = try LiveFrame.binderPage()
        let engine = CardDetectionEngine()
        let feed = FrameFeed(engine: engine)

        var counts: [Int] = []
        for index in 0..<60 {
            let sway = CGFloat(index)
            let shift = CGPoint(x: 7 * sin(sway * 0.31) + 4 * sin(sway * 0.83), y: 7 * cos(sway * 0.27))
            counts.append(try feed.outlines(of: LiveFrame.make(showing: page, shiftedBy: shift)).count)
        }

        let settled = counts.suffix(25)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(settled.min()), 8, "\(counts)")
        XCTAssertLessThanOrEqual(try XCTUnwrap(settled.max()), 9, "\(counts)")
    }

    func testACardThatMovedIsNotAlsoShownWhereAnEarlierFrameSawIt() throws {
        let card = CGRect(x: 800, y: 440, width: 240, height: 172)
        let moved = card.offsetBy(dx: 40, dy: 0)
        var search = LiveRectangleSearch()
        _ = outlines(after: LiveRectangleSearch.parts.count, framesOf: try LiveFrame.make(showing: [card]), in: &search)

        let observations = search.observations(in: try LiveFrame.make(showing: [moved]), at: 1)

        XCTAssertFalse(observations.isEmpty)
        for observation in observations {
            XCTAssertEqual(observation.boundingBox.midX * frame.width, moved.midX, accuracy: 8)
            XCTAssertEqual(search.timestamp(of: observation), 1)
        }
    }

    func testOutlinesKeepUpWithAMovingPhone() throws {
        let start = CGRect(x: 500, y: 300, width: 500, height: 358)
        let feed = FrameFeed(engine: CardDetectionEngine())
        for _ in 0..<15 { _ = try feed.outlines(of: LiveFrame.make(showing: [start])) }

        for step in 1...20 {
            let card = start.offsetBy(dx: CGFloat(step) * 8, dy: 0)
            let outline = try XCTUnwrap(feed.outlines(of: LiveFrame.make(showing: [card])).first)
            XCTAssertEqual(outline.boundingBox.midX * frame.width, card.midX, accuracy: 16, "step \(step)")
        }
    }

    // MARK: - Helpers

    private func outlines(
        after frames: Int, framesOf buffer: CVPixelBuffer, in search: inout LiveRectangleSearch
    ) -> [CGRect] {
        var observations = search.observations(in: buffer, at: 0)
        for _ in 1..<frames { observations = search.observations(in: buffer, at: 0) }
        return RectangleFilter().filter(observations, isLandscape: false).map { observation in
            let box = observation.boundingBox
            return CGRect(
                x: box.minX * frame.width, y: (1 - box.maxY) * frame.height,
                width: box.width * frame.width, height: box.height * frame.height)
        }
    }

    private func matches(_ found: CGRect, _ card: CGRect) -> Bool { RectangleFilter.iou(found, card) > 0.8 }

    /// Three rows of three cards in the middle of the frame, lying sideways as the sensor sees them.
    private func page(cardSize: CGSize, spacing: CGFloat) -> [CGRect] {
        let step = CGSize(width: cardSize.width + spacing, height: cardSize.height + spacing)
        let origin = CGPoint(
            x: (frame.width - step.width * 3 + spacing) / 2, y: (frame.height - step.height * 3 + spacing) / 2)
        return (0..<9).map { index in
            CGRect(
                origin: CGPoint(
                    x: origin.x + CGFloat(index % 3) * step.width, y: origin.y + CGFloat(index / 3) * step.height),
                size: cardSize)
        }
    }
}
