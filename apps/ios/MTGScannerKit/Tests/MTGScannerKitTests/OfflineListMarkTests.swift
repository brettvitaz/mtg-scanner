#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflineListMarkTests: XCTestCase {
    /// A very loose crop shows the mark too small and too far from the corner.
    func testTheMarkIsFoundInAVeryLooseCrop() throws {
      let mark = template()
      let detector = try OfflineListMark(template: mark)
      // The small print of a card with a 12 mm margin stands this high.
      let print = (88 * 0.026 + 12) / (88 + 24)
      let crop = card(with: mark, margin: 139)
      XCTAssertLessThan(try XCTUnwrap(detector.score(crop)), OfflineListMark.threshold)
      XCTAssertGreaterThan(try XCTUnwrap(detector.score(crop.trimmed(printHeight: print))), OfflineListMark.threshold)
    }

    func testOnlyLooseCropsAreTrimmed() throws {
      let crop = card(with: template(), margin: 139)
      for height in [nil, 0.01, 0.03, 0.069] {
        let same = try crop.trimmed(printHeight: height)
        XCTAssertEqual([same.width, same.height], [crop.width, crop.height], "\(height ?? -1)")
      }
      // 12 mm of margin is 139 pixels here, and about 3 mm of it stay.
      let trimmed = try crop.trimmed(printHeight: 0.128)
      XCTAssertEqual(trimmed.width, 730 + 2 * 35, accuracy: 24)
      XCTAssertEqual(trimmed.height, 1020 + 2 * 35, accuracy: 24)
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

    /// A 730 by 1020 card with the mark at its printed size, on a gray table.
    private func card(with mark: OfflineListMark.Template, margin: Int) -> OfflinePixels {
      let (width, height) = (730 + 2 * margin, 1020 + 2 * margin)
      var gray = [UInt8](repeating: 90, count: width * height)
      for y in margin..<(margin + 1020) {
        for x in margin..<(margin + 730) { gray[y * width + x] = 30 }
      }
      for (index, value) in mark.pixels.enumerated() {
        let (x, y) = (margin + 24 + index % mark.width, margin + 950 + index / mark.width)
        gray[y * width + x] = value
      }
      return OfflinePixels(rgba: gray.flatMap { [$0, $0, $0, 255] }, width: width, height: height)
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
