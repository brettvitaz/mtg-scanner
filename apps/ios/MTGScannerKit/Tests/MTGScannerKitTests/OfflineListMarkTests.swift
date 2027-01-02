#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflineListMarkTests: XCTestCase {
    /// A very loose crop shows the mark too small and too far from the corner.
    func testTheMarkIsFoundInVeryLooseCropsWithUnevenMargins() throws {
      let detector = try OfflineListMark(template: template())
      for margins in [Margins(left: 12, above: 12, below: 12), Margins(left: 12, above: 2, below: 2)] {
        let crop = card(margins)
        XCTAssertLessThan(try XCTUnwrap(detector.score(crop.pixels)), OfflineListMark.threshold, "\(margins)")
        XCTAssertGreaterThan(
          try score(crop, detector), OfflineListMark.threshold, "\(margins)")
      }
      let low = card(Margins(above: 12, below: 12))
      XCTAssertGreaterThan(try score(low, detector), OfflineListMark.threshold)
    }

    /// The mark can be read as letters, so the leftmost text starts at the mark and less of the margin is trimmed.
    func testTheMarkIsFoundWhenItIsReadAsText() throws {
      let detector = try OfflineListMark(template: template())
      let crop = card(Margins(left: 14, above: 2, below: 2, right: 2), print: "IU 171/274 C", printLeft: 2)
      XCTAssertGreaterThan(try score(crop, detector), OfflineListMark.threshold)
    }

    /// Trimming makes this crop wider than high, which must not count as a sideways one.
    func testAWideMarginOnlyBelowStillGetsASearch() throws {
      let detector = try OfflineListMark(template: template())
      let crop = card(Margins(left: 4, below: 16, right: 4))
      XCTAssertNotNil(try detector.reading(crop.pixels, around: crop.lines))
      let sideways = OfflinePixels(rgba: Array(repeating: 9, count: 32), width: 4, height: 2)
      XCTAssertNil(try detector.reading(sideways, around: []))
    }

    func testACropWithoutAMarginOrSmallPrintScoresAsBefore() throws {
      let detector = try OfflineListMark(template: template())
      let tight = card(Margins())
      XCTAssertEqual(
        try detector.reading(tight.pixels, around: tight.lines),
        .init(score: try XCTUnwrap(detector.score(tight.pixels))))
      let loose = card(Margins(left: 12, above: 12, below: 12))
      let title = [line("Storm Crow", y: 0.8)]
      XCTAssertEqual(
        try detector.reading(loose.pixels, around: title), .init(score: try XCTUnwrap(detector.score(loose.pixels))))
      XCTAssertEqual(try detector.reading(loose.pixels, around: loose.lines)?.isLoose, true)
    }

    func testThePrintHeightIsThatOfTheLowestUprightSmallPrint() {
      let lines = [
        line("Storm Crow", y: 0.8), line("158/280 C", y: 0.15), line("M19 • EN", y: 0.13),
        line("Wizards of the Coast", x: 0.5, y: 0.1), line("Flying", y: 0.09)
      ]
      XCTAssertEqual(OfflineFooter.printHeight(lines), 0.13)
      XCTAssertNil(OfflineFooter.printHeight([line("Storm Crow", y: 0.8), line("Flying", y: 0.1)]))
      let sideways = OfflineTextLine(text: "129/143", confidence: 1, x: 0.05, y: 0.1, width: 0.03, height: 0.08)
      XCTAssertNil(OfflineFooter.printHeight([sideways]))
    }

    private func score(
      _ crop: (pixels: OfflinePixels, lines: [OfflineTextLine]), _ detector: OfflineListMark
    ) throws -> Double {
      try XCTUnwrap(detector.reading(crop.pixels, around: crop.lines)).score
    }

    private func line(_ text: String, x: Double = 0.15, y: Double, width: Double = 0.2) -> OfflineTextLine {
      OfflineTextLine(text: text, confidence: 1, x: x, y: y, width: width, height: 0.02)
    }

    /// In millimeters.
    private struct Margins {
      var left = 0.0, above = 0.0, below = 0.0, right = 0.0
    }

    /// A dark card with the mark and its small print on a gray table, stretched to a card's shape like the app's crops.
    private func card(
      _ margins: Margins, print: String = "158/280 C", printLeft: Double = 3.6
    ) -> (pixels: OfflinePixels, lines: [OfflineTextLine]) {
      let mark = template()
      let (width, height) = (730, 1020)
      let (cropWidth, cropHeight) = (63 + margins.left + margins.right, 88 + margins.above + margins.below)
      var gray = [UInt8](repeating: 90, count: width * height)
      for index in gray.indices {
        // Millimeters from the card's upper left corner.
        let x = (Double(index % width) + 0.5) / Double(width) * cropWidth - margins.left
        let y = (Double(index / width) + 0.5) / Double(height) * cropHeight - margins.above
        guard x >= 0, x < 63, y >= 0, y < 88 else { continue }
        let column = Int((x - 2.1) * 11.59), row = Int((y - 82) * 11.59)
        let isMark = x >= 2.1 && y >= 82 && column < mark.width && row < mark.height
        gray[index] = isMark ? mark.pixels[row * mark.width + column] : 30
      }
      let print = line(print, x: (margins.left + printLeft) / cropWidth, y: (margins.below + 2.3) / cropHeight)
      let rules = line("Flying", x: (margins.left + 5) / cropWidth, y: 0.4, width: 53.6 / cropWidth)
      return (OfflinePixels(rgba: gray.flatMap { [$0, $0, $0, 255] }, width: width, height: height), [print, rules])
    }

    private func template() -> OfflineListMark.Template {
      let pixels = (0..<32 * 24).map { index -> UInt8 in
        let (x, y) = (index % 24, index / 24)
        return (x + y / 2) % 9 < 3 || (x > 8 && x < 15) ? 240 : 20
      }
      return OfflineListMark.Template(width: 24, height: 32, pixels: pixels)
    }
  }
#endif
