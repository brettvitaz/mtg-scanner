#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflineWhiteBorderTests: XCTestCase {
    private static let white: [UInt8] = [225, 225, 220]
    private static let black: [UInt8] = [24, 22, 20]
    private static let gold: [UInt8] = [188, 156, 88]
    private static let green: [UInt8] = [70, 120, 70]

    // MARK: - Border

    func testAWhiteBorderIsSeenInATightCropAndOnALightStation() {
      XCTAssertEqual(OfflineWhiteBorder.isSeen(card(border: Self.white)), true)
      XCTAssertEqual(OfflineWhiteBorder.isSeen(card(border: Self.white, table: Self.white, slack: 8)), true)
    }

    func testOneSpoiledSideDoesNotHideTheBorder() {
      XCTAssertEqual(OfflineWhiteBorder.isSeen(card(border: Self.white, left: Self.black)), true)
    }

    func testOneWhiteSideIsNotEnough() {
      XCTAssertEqual(OfflineWhiteBorder.isSeen(card(border: Self.black, left: Self.white)), false)
    }

    func testOtherBordersAreNotWhite() {
      for border in [Self.black, Self.gold] {
        XCTAssertEqual(OfflineWhiteBorder.isSeen(card(border: border)), false)
      }
    }

    /// The light station around a loose crop must not pass for the border.
    func testABlackBorderOnALightStationIsNotWhite() {
      for slack in [4, 8, 16, 32, 40, 48, 60] {
        let crop = card(border: Self.black, table: Self.white, slack: slack)
        XCTAssertEqual(OfflineWhiteBorder.isSeen(crop), false, "\(slack)")
      }
    }

    /// It looks just like a black border on a light station.
    func testAWhiteBorderAroundABlackFrameIsNotSure() {
      XCTAssertEqual(OfflineWhiteBorder.isSeen(card(border: Self.white, inner: Self.black)), false)
    }

    func testASidewaysOrTinyCropIsNotRead() {
      XCTAssertNil(OfflineWhiteBorder.isSeen(card(border: Self.white, width: 440, height: 315)))
      XCTAssertNil(OfflineWhiteBorder.isSeen(card(border: Self.white, width: 50, height: 70)))
    }

    // MARK: - Printing

    func testAWhiteBorderRulesOutTheBlackBorderedFoil() throws {
      for (set, year) in [("7ed", 2001), ("8ed", 2003), ("9ed", 2005)] {
        let choice = try choose([row(set, "170", year: year), row(set, "170★", year: year)], border: true)
        XCTAssertEqual(choice.row.collectorNumber, "170", set)
        XCTAssertTrue(choice.confident, set)
        XCTAssertEqual(choice.foil, false, set)
        XCTAssertEqual(choice.whiteBorder, true, set)
      }
    }

    func testAWhiteBorderWinsOverACloserPictureOfTheFoil() throws {
      let rows = [row("8ed", "170", year: 2003), row("8ed", "170★", year: 2003)]
      XCTAssertEqual(try choose(rows, scores: [0.88, 0.95], border: true).row.collectorNumber, "170")
    }

    func testWithoutAClearWhiteBorderThePrintingStaysUnsure() throws {
      for border in [false, nil] {
        let choice = try choose([row("8ed", "170", year: 2003), row("8ed", "170★", year: 2003)], border: border)
        XCTAssertFalse(choice.confident)
      }
    }

    func testAnotherEditionStillLeavesThePrintingUnsure() throws {
      let rows = [
        row("8ed", "170", year: 2003), row("8ed", "170★", year: 2003), row("p02", "170", year: 2003)
      ]
      XCTAssertFalse(try choose(rows, border: true).confident)
    }

    func testTheBorderIsReadOnlyWhenABlackBorderedFoilIsInQuestion() throws {
      // Tenth Edition has black borders on every card.
      for rows in [[row("8ed", "170", year: 2003)], [row("10e", "170", year: 2007), row("10e", "170★", year: 2007)]] {
        let choice = try OfflineChooser(catalog: rows, normalizer: OfflineTestSupport.normalizer()).choose(
          search: search(rows), text: text, listMark: { nil },
          whiteBorder: {
            XCTFail("No printing differs by its white border")
            return true
          })
        XCTAssertNil(choice.whiteBorder)
      }
    }

    // MARK: - Helpers

    private func row(_ set: String, _ number: String, year: Int) -> OfflineCatalogRow {
      OfflineCatalogRow(
        id: "\(set)-\(number)", name: "Fire", set: set, collectorNumber: number, artist: "David Martin", year: year,
        promo: false, odd: false, foil: number.hasSuffix("★"))
    }

    private var text: OfflineText {
      OfflineText(full: [
        OfflineTextLine(text: "Fire", confidence: 1, x: 0.1, y: 0.92, width: 0.3, height: 0.04),
        OfflineTextLine(text: "Inc. 170/350", confidence: 1, x: 0.05, y: 0.06, width: 0.3, height: 0.02)
      ])
    }

    private func search(_ rows: [OfflineCatalogRow], scores: [Float]? = nil) -> OfflineSearchResult {
      OfflineSearchResult(
        top: rows, scores: Dictionary(uniqueKeysWithValues: zip(rows.map(\.id), scores ?? rows.map { _ in 0.9 })))
    }

    private func choose(
      _ rows: [OfflineCatalogRow], scores: [Float]? = nil, border: Bool?
    ) throws -> OfflineChoice {
      try OfflineChooser(catalog: rows, normalizer: OfflineTestSupport.normalizer()).choose(
        search: search(rows, scores: scores), text: text, listMark: { nil }, whiteBorder: { border })
    }

    /// A card with a border of 4% of its width and `left` in place of the border's left side, on a table that shows
    /// `slack` pixels wide around it.
    private func card(
      border: [UInt8], inner: [UInt8] = green, left: [UInt8]? = nil, table: [UInt8] = black, slack: Int = 0,
      width: Int = 315, height: Int = 440
    ) -> OfflinePixels {
      let edge = max(width / 25, 1)
      var rgba = [UInt8]()
      rgba.reserveCapacity(width * height * 4)
      for y in 0..<height {
        for x in 0..<width {
          let depth = min(x, width - 1 - x, y, height - 1 - y) - slack
          let side = x - slack < edge ? left ?? border : border
          rgba += (depth < 0 ? table : depth < edge ? side : inner) + [255]
        }
      }
      return OfflinePixels(rgba: rgba, width: width, height: height)
    }
  }
#endif
