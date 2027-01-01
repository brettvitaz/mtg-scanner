#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflineListMarkTests: XCTestCase {
    /// A very loose crop shows the mark too small and too far from the corner.
    func testTheMarkIsFoundInVeryLooseCropsWithUnevenMargins() throws {
      let mark = template()
      let detector = try OfflineListMark(template: mark)
      for margins in [(left: 139, below: 139), (left: 139, below: 20), (left: 0, below: 139)] {
        let crop = card(with: mark, left: margins.left, below: margins.below)
        if margins.left > 0 {
          XCTAssertLessThan(try XCTUnwrap(detector.score(crop.pixels)), OfflineListMark.threshold, "\(margins)")
        }
        let trimmed = try crop.pixels.trimmed(around: crop.lines)
        XCTAssertGreaterThan(try XCTUnwrap(detector.score(trimmed)), OfflineListMark.threshold, "\(margins)")
      }
    }

    func testACropWithoutAMarginOrSmallPrintStaysWhole() throws {
      let tight = card(with: template(), left: 0, below: 0)
      let loose = card(with: template(), left: 139, below: 139)
      for (pixels, lines) in [(tight.pixels, tight.lines), (loose.pixels, [line("Storm Crow", y: 0.8)])] {
        let same = try pixels.trimmed(around: lines)
        XCTAssertEqual([same.width, same.height], [pixels.width, pixels.height])
      }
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

    private func line(_ text: String, x: Double = 0.15, y: Double) -> OfflineTextLine {
      OfflineTextLine(text: text, confidence: 1, x: x, y: y, width: 0.2, height: 0.02)
    }

    /// A 730 by 1020 card with the mark at its printed size and its small print, on a gray table. The margin above
    /// is as large as the one below.
    private func card(
      with mark: OfflineListMark.Template, left: Int, below: Int
    ) -> (pixels: OfflinePixels, lines: [OfflineTextLine]) {
      let (width, height) = (730 + left, 1020 + 2 * below)
      var gray = [UInt8](repeating: 90, count: width * height)
      for y in below..<(below + 1020) {
        for x in left..<width { gray[y * width + x] = 30 }
      }
      for (index, value) in mark.pixels.enumerated() {
        let (x, y) = (left + 24 + index % mark.width, below + 950 + index / mark.width)
        gray[y * width + x] = value
      }
      let print = line(
        "158/280 C", x: Double(left + 42) / Double(width), y: Double(below + 27) / Double(height))
      return (OfflinePixels(rgba: gray.flatMap { [$0, $0, $0, 255] }, width: width, height: height), [print])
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
