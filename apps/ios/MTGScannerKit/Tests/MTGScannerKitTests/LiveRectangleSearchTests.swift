import CoreVideo
import UIKit
import XCTest
@testable import MTGScannerKit

final class LiveRectangleSearchTests: XCTestCase {
    private let frame = CGSize(width: 1920, height: 1080)

    func testABinderPageAtNormalZoomShowsEveryCard() throws {
        // Cards of this size are about 11% of the frame's shorter side.
        let cards = page(cardSize: CGSize(width: 168, height: 120), spacing: 24)
        let buffer = try makeFrame(showing: cards)
        var search = LiveRectangleSearch()

        let found = outlines(after: LiveRectangleSearch.parts.count, framesOf: buffer, in: &search)

        for card in cards { XCTAssertTrue(found.contains { matches($0, card) }, "missed \(card)") }
        XCTAssertEqual(found.count, cards.count)
    }

    func testALargeCardShowsInTheFirstFrame() throws {
        let card = CGRect(x: 610, y: 290, width: 700, height: 500)
        let buffer = try makeFrame(showing: [card])
        var search = LiveRectangleSearch()

        let found = outlines(after: 1, framesOf: buffer, in: &search)

        XCTAssertEqual(found.count, 1)
        XCTAssertTrue(found.contains { matches($0, card) })
    }

    func testCardsTakenAwayDisappearOnceEveryPartHadItsTurn() throws {
        let buffer = try makeFrame(showing: page(cardSize: CGSize(width: 168, height: 120), spacing: 24))
        let empty = try makeFrame(showing: [])
        var search = LiveRectangleSearch()
        XCTAssertFalse(outlines(after: LiveRectangleSearch.parts.count, framesOf: buffer, in: &search).isEmpty)

        XCTAssertTrue(outlines(after: LiveRectangleSearch.parts.count, framesOf: empty, in: &search).isEmpty)
    }

    // MARK: - Helpers

    private func outlines(
        after frames: Int, framesOf buffer: CVPixelBuffer, in search: inout LiveRectangleSearch
    ) -> [CGRect] {
        var observations = search.observations(in: buffer)
        for _ in 1..<frames { observations = search.observations(in: buffer) }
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

    private func makeFrame(showing cards: [CGRect]) throws -> CVPixelBuffer {
        var created: CVPixelBuffer?
        let options = [kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary
        CVPixelBufferCreate(nil, Int(frame.width), Int(frame.height), kCVPixelFormatType_32BGRA, options, &created)
        let buffer = try XCTUnwrap(created)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let context = try XCTUnwrap(CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: Int(frame.width), height: Int(frame.height),
            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        context.setFillColor(UIColor(white: 0.85, alpha: 1).cgColor)
        context.fill(CGRect(origin: .zero, size: frame))
        context.setFillColor(UIColor(white: 0.1, alpha: 1).cgColor)
        for card in cards {
            // Core Graphics counts from the bottom, the cards from the top.
            context.fill(CGRect(
                x: card.minX, y: frame.height - card.maxY, width: card.width, height: card.height))
        }
        return buffer
    }
}
