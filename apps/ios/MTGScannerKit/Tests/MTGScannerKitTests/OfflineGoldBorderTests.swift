#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflineGoldBorderTests: XCTestCase {
    private static let gold: [UInt8] = [188, 156, 88]
    private static let black: [UInt8] = [24, 22, 20]
    /// The frame of a gold card, which shows at the edge when the crop is too tight.
    private static let inner: [UInt8] = [205, 180, 105]
    private static let wood: [UInt8] = [150, 105, 75]

    // MARK: - Border

    func testOnlyAGoldBorderIsSeen() throws {
      XCTAssertEqual(try XCTUnwrap(OfflineGoldBorder.score(card(border: Self.gold))), 1)
      for color in [Self.black, [235, 235, 230], Self.wood] {
        XCTAssertEqual(try XCTUnwrap(OfflineGoldBorder.score(card(border: color))), 0)
      }
    }

    func testAGoldFrameInsideABlackBorderIsNotSeen() throws {
      XCTAssertEqual(try XCTUnwrap(OfflineGoldBorder.score(card(border: Self.black, inner: Self.inner))), 0)
    }

    func testOneSpoiledSideDoesNotHideTheBorder() throws {
      let spoiled = card(border: Self.gold, left: [255, 255, 255])
      XCTAssertEqual(try XCTUnwrap(OfflineGoldBorder.score(spoiled)), 1)
    }

    func testOneGoldSideIsNotEnough() throws {
      let tilted = card(border: Self.black, left: Self.gold)
      XCTAssertEqual(try XCTUnwrap(OfflineGoldBorder.score(tilted)), 0)
    }

    func testASidewaysOrTinyCropHasNoScore() {
      XCTAssertNil(OfflineGoldBorder.score(card(border: Self.gold, width: 880, height: 630)))
      XCTAssertNil(OfflineGoldBorder.score(card(border: Self.gold, width: 50, height: 70)))
    }

    // MARK: - Printing

    func testAGoldBorderSelectsTheDeckCopyOverTheOriginal() throws {
      let choice = try choose([original, copy("wc01", "ar128")], border: 0.9)
      XCTAssertEqual(choice.row.set, "wc01")
      XCTAssertTrue(choice.confident)
      XCTAssertEqual(choice.goldBorder, 0.9)
    }

    func testAnotherBorderKeepsTheOriginalSure() throws {
      let choice = try choose([original, copy("wc01", "ar128")], border: 0.41)
      XCTAssertEqual(choice.row.set, "apc")
      XCTAssertTrue(choice.confident)
    }

    func testAnUnclearBorderLeavesThePrintingUnsure() throws {
      let choice = try choose([original, copy("wc01", "ar128")], border: 0.55)
      XCTAssertFalse(choice.confident)
      XCTAssertEqual(choice.printingMargin, 0, "The shown confidence follows from this")
    }

    func testCopiesFromSeveralDecksAreUnsure() throws {
      let choice = try choose([original, copy("wc01", "ar128"), copy("wc02", "bk128", year: 2002)], border: 0.9)
      XCTAssertTrue(choice.row.hasGoldBorder)
      XCTAssertFalse(choice.confident, "Only a signature tells the decks apart")
    }

    func testTheBorderIsReadOnlyForCardsWithAGoldCopy() throws {
      let choice = try OfflineChooser(catalog: [original], normalizer: OfflineTestSupport.normalizer()).choose(
        search: search([original]), text: text, listMark: { nil },
        goldBorder: {
          XCTFail("No copy of this card has a gold border")
          return 0.9
        })
      XCTAssertTrue(choice.confident)
      XCTAssertNil(choice.goldBorder)
    }

    func testTheFoilStarIsNotReadOnAGoldBorderedCard() throws {
      let rows = [original, copy("wc01", "ar128")]
      _ = try OfflineChooser(catalog: rows, normalizer: OfflineTestSupport.normalizer()).choose(
        search: search(rows), text: text, listMark: { nil },
        foilStar: {
          XCTFail("These cards were never sold as foils")
          return 0.9
        }, goldBorder: { 0.9 })
    }

    func testOnlyDeckAndCollectorSetsHaveAGoldBorder() {
      for set in ["ptc", "wc97", "wc98", "wc99", "wc00", "wc01", "wc02", "wc03", "wc04"] {
        XCTAssertTrue(copy(set, "1").hasGoldBorder, set)
      }
      for set in ["apc", "wth", "war", "f01", "wc05"] { XCTAssertFalse(copy(set, "1").hasGoldBorder, set) }
    }

    // MARK: - Helpers

    private var original: OfflineCatalogRow { row("apc", "128", year: 2001, odd: false) }

    private func copy(_ set: String, _ number: String, year: Int = 2001) -> OfflineCatalogRow {
      row(set, number, year: year, odd: true)
    }

    private func row(_ set: String, _ number: String, year: Int, odd: Bool) -> OfflineCatalogRow {
      OfflineCatalogRow(
        id: "\(set)-\(number)", name: "Fire", set: set, collectorNumber: number, artist: "David Martin", year: year,
        promo: false, odd: odd, foil: odd ? false : nil)
    }

    private var text: OfflineText {
      OfflineText(full: [
        OfflineTextLine(text: "Fire", confidence: 1, x: 0.1, y: 0.92, width: 0.3, height: 0.04),
        OfflineTextLine(
          text: "Inc. 128/143", confidence: 1, x: 0.5, y: 0.04, width: 0.3, height: 0.02)
      ])
    }

    private func search(_ rows: [OfflineCatalogRow]) -> OfflineSearchResult {
      OfflineSearchResult(top: rows, scores: Dictionary(uniqueKeysWithValues: rows.map { ($0.id, 0.9) }))
    }

    private func choose(_ rows: [OfflineCatalogRow], border: Double?) throws -> OfflineChoice {
      try OfflineChooser(catalog: rows, normalizer: OfflineTestSupport.normalizer()).choose(
        search: search(rows), text: text, listMark: { nil }, goldBorder: { border })
    }

    /// A card with a border of 4% of its width, and `left` in place of the border's left side.
    private func card(
      border: [UInt8], inner: [UInt8] = [90, 110, 140], left: [UInt8]? = nil, width: Int = 630, height: Int = 880
    ) -> OfflinePixels {
      let edge = max(width / 25, 1)
      var rgba = [UInt8]()
      rgba.reserveCapacity(width * height * 4)
      for y in 0..<height {
        for x in 0..<width {
          let isInside = (edge..<width - edge).contains(x) && (edge..<height - edge).contains(y)
          rgba += (isInside ? inner : (x < edge ? left ?? border : border)) + [255]
        }
      }
      return OfflinePixels(rgba: rgba, width: width, height: height)
    }
  }
#endif
