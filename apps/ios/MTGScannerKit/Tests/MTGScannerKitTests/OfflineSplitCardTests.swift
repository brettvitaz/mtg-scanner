#if DEBUG
  import UIKit
  import XCTest
  @testable import MTGScannerKit

  final class OfflineSplitCardTests: XCTestCase {
    // MARK: - Recognizing the layout

    func testACardWithSidewaysTextIsSplitIntoItsUprightHalves() throws {
      let split = try XCTUnwrap(OfflineSplitCard(sidewaysCard(), lines: lines(sideways: 4, upright: 1)))
      XCTAssertEqual(split.halves.map(\.width), [440, 440])
      XCTAssertEqual(split.halves.map(\.height), [630, 630])
      // The left half is the lower half of the sideways crop, and its top is the crop's left edge.
      XCTAssertEqual(split.halves.map { $0.rgba[0] }, [10, 200])
    }

    func testUprightCardsAndTooLittleTextAreNotSplit() throws {
      XCTAssertNil(try OfflineSplitCard(sidewaysCard(), lines: lines(sideways: 0, upright: 5)))
      XCTAssertNil(try OfflineSplitCard(sidewaysCard(), lines: lines(sideways: 2, upright: 0)))
      XCTAssertNil(try OfflineSplitCard(sidewaysCard(), lines: lines(sideways: 3, upright: 3)))
      let landscape = OfflinePixels(rgba: [UInt8](repeating: 0, count: 88 * 63 * 4), width: 88, height: 63)
      XCTAssertNil(try OfflineSplitCard(landscape, lines: lines(sideways: 5, upright: 0)))
    }

    // MARK: - Lying the other way

    /// Station turns sideways cards clockwise, so the text of a split card that lies readably runs down.
    func testTextThatRunsDownIsToldFromTextThatRunsUp() throws {
      for turns in [1, 3] {
        let card = try drawnSplitCard(quarterTurns: turns)
        let lines = try OfflineVision.lines(on: card, words: [])
        XCTAssertNotNil(try OfflineSplitCard(card, lines: lines), "\(turns) turns")
        XCTAssertEqual(OfflineSplitCard.runsDown(card, lines: lines), turns == 1, "\(turns) turns")
        let over = card.turnedOver()
        let overLines = try OfflineVision.lines(on: over, words: [])
        XCTAssertEqual(OfflineSplitCard.runsDown(over, lines: overLines), turns == 3, "\(turns) turns, turned over")
      }
      let upright = try drawnSplitCard(quarterTurns: 0)
      XCTAssertFalse(OfflineSplitCard.runsDown(upright, lines: try OfflineVision.lines(on: upright, words: [])))
    }

    func testOnlyACardThatRunsDownAndLooksBetterTurnedOverIsTurned() throws {
      let down = try drawnSplitCard(quarterTurns: 1)
      let up = try drawnSplitCard(quarterTurns: 3)
      let worse = OfflineSearchResult(top: [], scores: ["a": 0.9])
      let better = OfflineSearchResult(top: [], scores: ["a": 0.95])
      let downLines = try OfflineVision.lines(on: down, words: [])
      let upLines = try OfflineVision.lines(on: up, words: [])
      let turned = try OfflineSplitCard.turnedOver(down, lines: downLines, search: worse) { _ in better }
      XCTAssertEqual(turned?.card.rgba, down.turnedOver().rgba)
      XCTAssertEqual(turned?.search.scores, better.scores)
      // The lower half of an aftermath card runs down although the card stands upright.
      XCTAssertNil(try OfflineSplitCard.turnedOver(down, lines: downLines, search: better) { _ in worse })
      XCTAssertNil(
        try OfflineSplitCard.turnedOver(up, lines: upLines, search: worse) { _ in
          XCTFail("searched again")
          return better
        })
    }

    /// The small print of both halves is read, and only once they stand upright.
    func testTheSmallPrintOfBothHalvesIsRead() throws {
      let card = try drawnSplitCard(quarterTurns: 3)
      let split = try XCTUnwrap(OfflineSplitCard(card, lines: OfflineVision.lines(on: card, words: [])))
      let print = try split.footer(words: []).map(\.text).joined(separator: " ")
      XCTAssertTrue(print.contains("128/143"), print)
      XCTAssertTrue(print.contains("129/143"), print)
    }

    /// A split card 880 pixels wide, turned clockwise by quarter turns.
    private func drawnSplitCard(quarterTurns: Int) throws -> OfflinePixels {
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let size = CGSize(width: 880, height: 630)
      let flat = UIGraphicsImageRenderer(size: size, format: format).image { context in
        UIColor.white.setFill()
        context.fill(CGRect(origin: .zero, size: size))
        for (x, title, number) in [(CGFloat(30), "Illusion", "128/143"), (470, "Reality", "129/143")] {
          let draw = { (text: String, y: CGFloat, height: CGFloat) in
            (text as NSString).draw(
              at: CGPoint(x: x, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: height)])
          }
          draw(title + " of nature", 30, 34)
          draw("Target creature becomes", 400, 28)
          draw("the color of your choice", 440, 28)
          draw("Wizards of the Coast " + number, 580, 20)
        }
      }
      let image = try XCTUnwrap(flat.cgImage)
      let turned = quarterTurns == 0
        ? image : try XCTUnwrap(TurnedPhoto(image, degrees: CGFloat(90 * quarterTurns))).image
      return try pixels(of: turned)
    }

    /// A 630 by 880 crop whose lower half is darker. A marked corner shows which way it was turned.
    private func sidewaysCard() -> OfflinePixels {
      var rgba = [UInt8](repeating: 255, count: 630 * 880 * 4)
      for y in 0..<880 {
        for x in 0..<630 {
          let isEdge = x < 100
          let value: UInt8 = y < 440 ? (isEdge ? 200 : 150) : (isEdge ? 10 : 50)
          for channel in 0..<3 { rgba[(y * 630 + x) * 4 + channel] = value }
        }
      }
      return OfflinePixels(rgba: rgba, width: 630, height: 880)
    }

    private func lines(sideways: Int, upright: Int) -> [OfflineTextLine] {
      let tall = OfflineTextLine(text: "Destroy target", confidence: 1, x: 0.5, y: 0.1, width: 0.04, height: 0.3)
      let wide = OfflineTextLine(text: "Destroy target", confidence: 1, x: 0.1, y: 0.5, width: 0.4, height: 0.03)
      let short = OfflineTextLine(text: "1B", confidence: 1, x: 0.1, y: 0.5, width: 0.05, height: 0.02)
      return Array(repeating: tall, count: sideways) + Array(repeating: wide, count: upright) + [short, short, short]
    }

    /// Draws the image directly, because a clean checkout has no JPEG decoder.
    private func pixels(of image: CGImage) throws -> OfflinePixels {
      var rgba = [UInt8](repeating: 0, count: image.width * image.height * 4)
      let context = CGContext(
        data: &rgba, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      try XCTUnwrap(context).draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      return OfflinePixels(rgba: rgba, width: image.width, height: image.height)
    }

    // MARK: - Marks

    func testTheListMarkIsSearchedAtItsPrintedSize() throws {
      let mark = markTemplate()
      let detector = try OfflineListMark(template: mark)
      let half = half(with: mark)
      XCTAssertGreaterThan(try XCTUnwrap(detector.score(half, cardHeight: 1020)), 0.95)
      XCTAssertLessThan(try XCTUnwrap(detector.score(half)), OfflineListMark.threshold)
    }

    /// Since 2015 split cards carry their mark and small print where other cards do.
    func testTheListMarkIsAlsoFoundWhereOtherCardsCarryIt() throws {
      let mark = markTemplate()
      let detector = try OfflineListMark(template: mark)
      for isOld in [true, false] {
        let card = splitCard(with: mark, isOld: isOld)
        let split = try XCTUnwrap(OfflineSplitCard(card, lines: lines(sideways: 4, upright: 0)))
        XCTAssertGreaterThan(try XCTUnwrap(split.listMark(detector)).score, 0.95, "old layout: \(isOld)")
      }
    }

    /// A 730 by 1020 crop with the mark in the corner of the left half, or in its own lower left corner.
    private func splitCard(with mark: OfflineListMark.Template, isOld: Bool) -> OfflinePixels {
      var gray = [UInt8](repeating: 30, count: 730 * 1020)
      for (index, value) in mark.pixels.enumerated() {
        let (column, row) = (24 + index % mark.width, index / mark.width)
        // Turning the card clockwise moves the point (x, y) of the crop to (1019 - y, x).
        let position = isOld ? (1019 - column) * 730 + 660 + row : (940 + row) * 730 + column
        gray[position] = value
      }
      return OfflinePixels(rgba: gray.flatMap { [$0, $0, $0, 255] }, width: 730, height: 1020)
    }

    private func markTemplate() -> OfflineListMark.Template {
      let pixels = (0..<32 * 24).map { index -> UInt8 in
        let (x, y) = (index % 24, index / 24)
        return (x + y / 2) % 9 < 3 || (x > 8 && x < 15) ? 240 : 20
      }
      return OfflineListMark.Template(width: 24, height: 32, pixels: pixels)
    }

    /// The left half of a split card 1020 pixels long, with the mark in its lower left corner.
    private func half(with mark: OfflineListMark.Template) -> OfflinePixels {
      var gray = [UInt8](repeating: 30, count: 510 * 730)
      for (index, value) in mark.pixels.enumerated() {
        gray[(660 + index / mark.width) * 510 + 24 + index % mark.width] = value
      }
      return OfflinePixels(rgba: gray.flatMap { [$0, $0, $0, 255] }, width: 510, height: 730)
    }

    /// A crop that cuts off part of the mark still shows the small print beside it.
    func testSmallPrintOfAHalfDoesNotProveThatTheListMarkIsMissing() throws {
      let rows = [row("apc", number: "128"), row("plst", number: "APC-128")]
      let chooser = OfflineChooser(catalog: rows, normalizer: try OfflineTestSupport.normalizer())
      let search = OfflineSearchResult(top: rows, scores: ["apc128": 0.9, "plstAPC-128": 0.9])
      let name = OfflineTextLine(text: "fire // ice", confidence: 1, x: 0.1, y: 0.92, width: 0.3, height: 0.04)
      let number = OfflineTextLine(text: "Inc. 128/143", confidence: 1, x: 0.05, y: 0.04, width: 0.3, height: 0.02)
      let text = OfflineText(full: [name], halves: [number])
      XCTAssertFalse(try chooser.choose(search: search, text: text, listMark: { .init(score: 0.7) }).confident)
      let marked = try chooser.choose(search: search, text: text, listMark: { .init(score: 0.9) })
      XCTAssertEqual(marked.row.set, "plst")
      XCTAssertTrue(marked.confident)
      let upright = OfflineText(full: [name], footer: [number])
      XCTAssertTrue(try chooser.choose(search: search, text: upright, listMark: { .init(score: 0.3) }).confident)
    }

    /// Text of the other half can stand in the footer, still sideways. The mark's corner is elsewhere then.
    func testSidewaysPrintInTheFooterDoesNotProveThatTheListMarkIsMissing() throws {
      let rows = [row("apc", number: "129"), row("plst", number: "APC-129")]
      let chooser = OfflineChooser(catalog: rows, normalizer: try OfflineTestSupport.normalizer())
      let search = OfflineSearchResult(top: rows, scores: ["apc129": 0.9, "plstAPC-129": 0.9])
      let name = OfflineTextLine(text: "fire // ice", confidence: 1, x: 0.1, y: 0.92, width: 0.3, height: 0.04)
      let number = OfflineTextLine(text: "Inc. 129/143", confidence: 1, x: 0.04, y: 0.03, width: 0.03, height: 0.12)
      let text = OfflineText(full: [name], footer: [number])
      XCTAssertFalse(try chooser.choose(search: search, text: text, listMark: { .init(score: 0.28) }).confident)
    }

    func testTheSplitPromosCarryTheStamp() {
      XCTAssertTrue(row("f06", number: "11a").hasPromoStamp)
      XCTAssertTrue(row("f06", number: "12a").hasPromoStamp)
      XCTAssertFalse(row("f11", number: "12a").hasPromoStamp)
    }

    private func row(_ set: String, number: String) -> OfflineCatalogRow {
      OfflineCatalogRow(
        id: set + number, name: "fire // ice", set: set, collectorNumber: number, artist: "", year: 2006,
        promo: true, odd: false, foil: true)
    }
  }
#endif
