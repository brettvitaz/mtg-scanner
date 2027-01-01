#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflineGoldBorderTests: XCTestCase {
    private static let gold: [UInt8] = [188, 156, 88]
    private static let black: [UInt8] = [24, 22, 20]
    /// The frame of a gold card, which shows at the edge when the crop is too tight.
    private static let inner: [UInt8] = [205, 180, 105]
    /// The light wood of a real table in a photo.
    private static let wood: [UInt8] = [192, 150, 102]
    private static let blue: [UInt8] = [90, 110, 140]

    // MARK: - Border

    func testAGoldBorderIsSeenInATightCropAndOnAnyTable() {
      let tables = [(Self.black, 0), (Self.wood, 8), (Self.wood, 16), ([215, 213, 208], 6), (Self.black, 6)]
      for (table, slack) in tables {
        let crop = card(border: Self.gold, table: table, slack: slack)
        XCTAssertEqual(OfflineGoldBorder.read(crop), .gold, "\(table) \(slack)")
      }
    }

    func testOtherBordersAreNotGold() {
      for border in [Self.black, [235, 235, 230], [150, 40, 40]] {
        XCTAssertEqual(OfflineGoldBorder.read(card(border: border)), .other)
        XCTAssertEqual(OfflineGoldBorder.read(card(border: border, table: Self.black, slack: 10)), .other)
      }
    }

    func testAnOrdinaryCardOnLightWoodIsNotAGoldBorder() throws {
      for border in [Self.black, [235, 235, 230]] {
        for slack in [8, 11, 16] {
          let crop = card(border: border, table: Self.wood, slack: slack)
          let reading = try XCTUnwrap(OfflineGoldBorder.read(crop))
          XCTAssertTrue([.enclosed, .other].contains(reading), "\(border) \(slack) \(reading)")
        }
      }
    }

    func testAGoldFrameInsideABlackBorderIsNotAGoldBorder() {
      let padded = card(border: Self.black, inner: Self.inner, table: Self.black, slack: 8)
      XCTAssertEqual(OfflineGoldBorder.read(padded), .other)
      let tight = card(border: Self.black, inner: Self.inner)
      XCTAssertEqual(OfflineGoldBorder.read(tight), .deep, "A tight crop is unclear")
    }

    func testAGoldBorderFarInsideTheCropIsUnclear() {
      XCTAssertEqual(OfflineGoldBorder.read(card(border: Self.gold, table: Self.black, slack: 15)), .deep)
    }

    func testOneSpoiledSideDoesNotHideTheBorder() {
      XCTAssertEqual(OfflineGoldBorder.read(card(border: Self.gold, left: [255, 255, 255])), .gold)
    }

    func testOneGoldSideIsNotEnough() {
      XCTAssertEqual(OfflineGoldBorder.read(card(border: Self.black, left: Self.gold)), .other)
    }

    func testASidewaysOrTinyCropIsNotRead() {
      XCTAssertNil(OfflineGoldBorder.read(card(border: Self.gold, width: 440, height: 315)))
      XCTAssertNil(OfflineGoldBorder.read(card(border: Self.gold, width: 50, height: 70)))
    }

    // MARK: - Printing

    func testAGoldBorderSelectsTheDeckCopyOverTheOriginal() throws {
      let rows = [original, copy("wc01", "ar128")]
      let choice = try choose(rows, scores: [0.88, 0.9], border: .gold)
      XCTAssertEqual(choice.row.set, "wc01")
      XCTAssertTrue(choice.confident)
      XCTAssertEqual(choice.goldBorder, .gold)
      let open = try choose(rows, scores: [0.9, 0.9], border: .gold)
      XCTAssertEqual(open.row.set, "wc01")
      XCTAssertFalse(open.confident, "The picture must agree")
    }

    func testAnotherBorderKeepsTheOriginalSure() throws {
      let choice = try choose([original, copy("wc01", "ar128")], border: .other)
      XCTAssertEqual(choice.row.set, "apc")
      XCTAssertTrue(choice.confident)
    }

    func testAnUnclearBorderLeavesThePrintingUnsure() throws {
      let choice = try choose([original, copy("wc01", "ar128")], border: .deep)
      XCTAssertFalse(choice.confident)
      XCTAssertEqual(choice.printingMargin, 0, "The shown confidence follows from this")
    }

    func testThePictureDoesNotOverruleADeepBandOrAnotherBorder() throws {
      let rows = [original, copy("wc01", "ar128")]
      XCTAssertFalse(try choose(rows, scores: [0.9, 0.8], border: .deep).confident)
      let other = try choose(rows, scores: [0.88, 0.9], border: .other)
      XCTAssertEqual(other.row.set, "apc")
      XCTAssertTrue(other.confident)
    }

    func testThePictureDecidesWhatAnEnclosedGoldBandMeans() throws {
      let rows = [original, copy("wc01", "ar128")]
      let ordinary = try choose(rows, scores: [0.9, 0.86], border: .enclosed)
      XCTAssertEqual(ordinary.row.set, "apc")
      XCTAssertTrue(ordinary.confident, "An ordinary card on a wooden table")
      XCTAssertFalse(try choose(rows, scores: [0.88, 0.9], border: .enclosed).confident)
    }

    /// Warm light can make a white border look gold.
    func testAGoldBandIsNotEnoughWhenThePictureIsTheOriginals() throws {
      let rows = [original, copy("wc01", "ar128")]
      let close = try choose(rows, scores: [0.9, 0.89], border: .gold)
      XCTAssertEqual(close.row.set, "apc")
      XCTAssertFalse(close.confident)
      let clear = try choose(rows, scores: [0.9, 0.84], border: .gold)
      XCTAssertEqual(clear.row.set, "apc")
      XCTAssertTrue(clear.confident)
    }

    func testACardThatOnlyExistsWithAGoldBorderIsSureOnlyWhenItIsSeen() throws {
      for border in [OfflineGoldBorder.Reading.gold, .deep, .enclosed, .other] {
        XCTAssertEqual(try choose([copy("wc01", "ar128")], border: border).confident, border == .gold, border.rawValue)
      }
    }

    /// The pictures differ too little to tell a white border in warm light from a gold one.
    func testAGoldBandDoesNotOverruleAnotherCardsNumber() throws {
      let rows = [row("usg", "66", year: 1998, odd: false), row("7ed", "65", year: 2001, odd: false),
        copy("wc00", "nl66", year: 2000)]
      let scores: [Float] = [0.88, 0.88, 0.9]
      XCTAssertFalse(try choose(rows, scores: scores, border: .gold, print: "65/350").confident)
      let own = try choose(rows, scores: scores, border: .gold, print: "66/350")
      XCTAssertEqual(own.row.set, "wc00")
      XCTAssertTrue(own.confident)
    }

    func testTheBorderIsNotReadWhenThePrintedCodeIsAnOrdinaryCards() throws {
      let rows = [row("m21", "65", year: 2020, odd: false), copy("wc00", "nl66", year: 2000)]
      let choice = try choose(rows, border: .deep, print: "065/274 C", "M21 • EN David Martin")
      XCTAssertEqual(choice.row.set, "m21")
      XCTAssertTrue(choice.confident)
      XCTAssertNil(choice.goldBorder)
    }

    func testANearTieOfThePicturesLeavesAnEnclosedGoldBandUnsure() throws {
      let rows = [original, copy("wc01", "ar128")]
      XCTAssertFalse(try choose(rows, scores: [0.9, 0.899], border: .enclosed).confident)
      XCTAssertTrue(try choose(rows, scores: [0.9, 0.885], border: .enclosed).confident)
    }

    func testABorderThatCannotBeReadLeavesThePrintingUnsure() throws {
      XCTAssertFalse(try choose([original, copy("wc01", "ar128")], border: nil).confident)
      XCTAssertFalse(try choose([copy("wc01", "ar128")], border: nil).confident)
    }

    func testCopiesFromSeveralDecksAreUnsure() throws {
      let rows = [original, copy("wc01", "ar128"), copy("wc02", "bk128", year: 2002)]
      let choice = try choose(rows, scores: [0.8, 0.9, 0.9], border: .gold)
      XCTAssertTrue(choice.row.hasGoldBorder)
      XCTAssertFalse(choice.confident, "Only a signature tells the decks apart")
    }

    func testTheBorderIsReadOnlyForCardsWithAGoldCopy() throws {
      let choice = try OfflineChooser(catalog: [original], normalizer: OfflineTestSupport.normalizer()).choose(
        search: search([original]), text: text, listMark: { nil },
        goldBorder: {
          XCTFail("No copy of this card has a gold border")
          return .gold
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
        }, goldBorder: { .gold })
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

    private var text: OfflineText { text(["Inc. 128/143"]) }

    private func text(_ print: [String]) -> OfflineText {
      OfflineText(full: [
        OfflineTextLine(text: "Fire", confidence: 1, x: 0.1, y: 0.92, width: 0.3, height: 0.04)
      ] + print.enumerated().map { index, line in
        OfflineTextLine(text: line, confidence: 1, x: 0.05, y: 0.06 - 0.02 * Double(index), width: 0.3, height: 0.02)
      })
    }

    private func search(_ rows: [OfflineCatalogRow]) -> OfflineSearchResult {
      OfflineSearchResult(top: rows, scores: Dictionary(uniqueKeysWithValues: rows.map { ($0.id, 0.9) }))
    }

    private func choose(
      _ rows: [OfflineCatalogRow], scores: [Float]? = nil, border: OfflineGoldBorder.Reading?,
      print: String...
    ) throws -> OfflineChoice {
      let scores = Dictionary(uniqueKeysWithValues: zip(rows.map(\.id), scores ?? rows.map { _ in 0.9 }))
      return try OfflineChooser(catalog: rows, normalizer: OfflineTestSupport.normalizer()).choose(
        search: OfflineSearchResult(top: rows, scores: scores), text: print.isEmpty ? text : text(print),
        listMark: { nil }, goldBorder: { border })
    }

    /// A card with a border of 4% of its width and `left` in place of the border's left side, on a table that shows
    /// `slack` pixels wide around it.
    private func card(
      border: [UInt8], inner: [UInt8] = blue, left: [UInt8]? = nil, table: [UInt8] = black, slack: Int = 0,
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
