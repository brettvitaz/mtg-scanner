#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflineArtStampTests: XCTestCase {
    // MARK: - Date

    func testADateIsReadEvenWhenHalfOfItIsMisread() {
      for text in ["21-22 April 2018", "- 29-30 Seplember 20183", "2018", "7 8 July 2018", "29-30 Sumember ?"] {
        XCTAssertEqual(OfflineArtStamp.date(in: [line(text)], year: 2018), .prerelease, text)
      }
    }

    func testManyDigitsLeaveTheDateUnclear() {
      for text in ["0 91 B no 7021", "12018", "98-99 April"] {
        XCTAssertEqual(OfflineArtStamp.date(in: [line(text)], year: 2018), .unclear, text)
      }
    }

    func testAnotherYearLeavesTheDateUnclear() {
      for text in ["21-22 April 2016", "21-22 April 2019", "2017"] {
        XCTAssertEqual(OfflineArtStamp.date(in: [line(text)], year: 2018), .unclear, text)
      }
    }

    func testTheSmallPrintOfACardAboveIsNotADate() {
      for text in ["™ & © 2018 Wizards of the Coast", "TM & 2018 Wizards", "© 2018", "2018 of the Coast, Inc."] {
        XCTAssertNil(OfflineArtStamp.date(in: [line(text)], year: 2018), text)
      }
    }

    func testOtherTextIsNotADate() {
      for text in ["re - Sphinx", "4 20", "1-2 Goblin tokens", "Creature — Human", ""] {
        XCTAssertNil(OfflineArtStamp.date(in: [line(text)], year: 2018), text)
      }
      XCTAssertNil(OfflineArtStamp.date(in: [], year: 2018))
    }

    func testOnlyLinesAtTheLowerRightOfTheArtCount() {
      let date = line("21-22 April 2018")
      let copyright = line("2018 Wizards", x: 0.6, y: 0.03)
      let left = line("2018", x: 0.1)
      XCTAssertEqual(OfflineArtStamp.dateLines([copyright, date, left]).map(\.text), [date.text])
    }

    // MARK: - Planeswalker symbol

    func testTheSymbolIsFoundInEitherShade() throws {
      for contrast in [0.6, -0.6] {
        let score = try XCTUnwrap(OfflineArtStamp.planeswalkerScore(card(contrast: contrast)))
        XCTAssertGreaterThan(score, 0.8)
      }
    }

    func testNoSymbolAndOneElsewhereAreNotTheStamp() throws {
      XCTAssertLessThan(try XCTUnwrap(OfflineArtStamp.planeswalkerScore(card(contrast: 0))), OfflineArtStamp.seen)
      let moved = try OfflineArtStamp.planeswalkerScore(card(contrast: 0.6, shift: 80))
      XCTAssertLessThan(try XCTUnwrap(moved), OfflineArtStamp.seen)
      XCTAssertNil(try OfflineArtStamp.planeswalkerScore(OfflinePixels(rgba: [], width: 680, height: 488)))
    }

    // MARK: - Choosing the printing

    func testADateInTheCardsTextSelectsThePrereleasePromo() throws {
      let choice = try choose([ordinary, prerelease], lines: [line("21-22 April 2018")])
      XCTAssertEqual(choice.row.collectorNumber, "86s")
      XCTAssertTrue(choice.confident)
      XCTAssertEqual(choice.foil, true)
      XCTAssertFalse(choice.isFoilAssumed)
      XCTAssertEqual(choice.artStamp, .prerelease)
    }

    func testTheArtIsReadAgainWhenTheCardsTextShowsNoDate() throws {
      let choice = try choose([ordinary, prerelease], dateStamp: { [self.line("21-22 April 2018")] })
      XCTAssertEqual(choice.row.collectorNumber, "86s")
      XCTAssertTrue(choice.confident)
    }

    func testAnUnclearDateLeavesThePrintingUnsure() throws {
      let choice = try choose([ordinary, prerelease], dateStamp: { [self.line("0 91 B no 7021")] })
      XCTAssertEqual(choice.row.collectorNumber, "86")
      XCTAssertFalse(choice.confident)
    }

    func testWithoutAStampTheOrdinaryPrintingStaysSure() throws {
      let choice = try choose([ordinary, prerelease, pack], symbol: 0.28)
      XCTAssertEqual(choice.row.collectorNumber, "86")
      XCTAssertTrue(choice.confident)
      XCTAssertNil(choice.artStamp)
    }

    func testTheArtOfANonfoilCardIsNotReadAgain() throws {
      let choice = try choose([ordinary, prerelease], code: "DOM • EN", dateStamp: {
        XCTFail("Every prerelease card is a foil")
        return []
      })
      XCTAssertEqual(choice.row.collectorNumber, "86")
    }

    func testTheArtIsSearchedOnlyForACardWithAStampedPromo() throws {
      let other = row("pgrn", "86s", promo: true)
      _ = try choose([ordinary, other], dateStamp: {
        XCTFail("This promo belongs to another set")
        return []
      }, planeswalkerStamp: {
        XCTFail("No promo pack has this card")
        return nil
      })
    }

    func testTheSymbolSelectsThePromoPackCard() throws {
      let choice = try choose([ordinary, prerelease, pack], symbol: 0.5)
      XCTAssertEqual(choice.row.collectorNumber, "86p")
      XCTAssertTrue(choice.confident)
      XCTAssertEqual(choice.artStamp, .promoPack)
      XCTAssertNotEqual(choice.foil, true, "Promo packs hold both finishes")
    }

    func testAWeakSymbolLeavesThePrintingUnsure() throws {
      let choice = try choose([ordinary, pack], symbol: 0.35)
      XCTAssertFalse(choice.confident)
      XCTAssertEqual(choice.artStamp, .unclear)
    }

    func testAFailedSearchKeepsTheOrdinaryPrinting() throws {
      let choice = try choose(
        [ordinary, prerelease, pack], dateStamp: { throw OfflineError.invalidImage },
        planeswalkerStamp: { throw OfflineError.invalidImage })
      XCTAssertEqual(choice.row.collectorNumber, "86")
      XCTAssertTrue(choice.confident)
    }

    /// The List copies the ordinary small print, and its picture can be the closest one.
    func testTheStampIsFoundWhenTheListReprintRanksFirst() throws {
      let rows = [row("plst", "DOM-86", promo: false), ordinary, prerelease, pack]
      let date = [line("21-22 April 2018")]
      for choice in [
        try choose(rows, scores: [0.96, 0.9, 0.9, 0.9], lines: date),
        try choose(rows, scores: [0.96, 0.9, 0.9, 0.9], dateStamp: { date })
      ] {
        XCTAssertEqual(choice.row.collectorNumber, "86s")
        XCTAssertTrue(choice.confident)
      }
      let choice = try choose(rows, scores: [0.96, 0.9, 0.9, 0.9], symbol: 0.5)
      XCTAssertEqual(choice.row.collectorNumber, "86p")
      XCTAssertTrue(choice.confident)
    }

    /// The release promo has a date too, and no suffix in its number.
    func testTheDateOfAReleasePromoLeavesThePrintingUnsure() throws {
      let rows = [ordinary, prerelease, row("pdom", "86", promo: true, foil: true)]
      let choice = try choose(rows, number: "086/269 P launch", lines: [line("27 April 2018")])
      XCTAssertFalse(choice.confident)
      XCTAssertNotEqual(choice.row.collectorNumber, "86s")
    }

    func testADateOnANonfoilCardLeavesThePrintingUnsure() throws {
      let choice = try choose([ordinary, prerelease], lines: [line("21-22 April 2018")], code: "DOM • EN")
      XCTAssertFalse(choice.confident)
    }

    func testComicConPrintSelectsThePromo() throws {
      let rows = [ordinary, row("ps18", "86", promo: true)]
      // The test normalizer keeps only lowercase letters.
      let choice = try choose(rows, number: "086/269 M sdcc")
      XCTAssertEqual(choice.row.set, "ps18")
      XCTAssertTrue(choice.confident)
      XCTAssertEqual(try choose(rows).row.set, "dom")
    }

    // MARK: - Helpers

    private var ordinary: OfflineCatalogRow { row("dom", "86", promo: false) }
    private var prerelease: OfflineCatalogRow { row("pdom", "86s", promo: true, foil: true) }
    private var pack: OfflineCatalogRow { row("pdom", "86p", promo: true) }

    private func row(_ set: String, _ number: String, promo: Bool, foil: Bool? = nil) -> OfflineCatalogRow {
      OfflineCatalogRow(
        id: "\(set)-\(number)", name: "Fire", set: set, collectorNumber: number, artist: "David Martin", year: 2018,
        promo: promo, odd: false, foil: foil)
    }

    private func line(_ text: String, x: Double = 0.55, y: Double = 0.46) -> OfflineTextLine {
      OfflineTextLine(text: text, confidence: 1, x: x, y: y, width: 0.35, height: 0.02)
    }

    private func choose(
      _ rows: [OfflineCatalogRow], scores: [Float]? = nil, number: String = "086/269 R",
      lines: [OfflineTextLine] = [], code: String = "DOM EN", symbol: Double? = nil,
      dateStamp: () throws -> [OfflineTextLine] = { [] }, planeswalkerStamp: (() throws -> Double?)? = nil
    ) throws -> OfflineChoice {
      let print = [number, code, "2018 Wizards"].enumerated().map { index, text in
        OfflineTextLine(text: text, confidence: 1, x: 0.08, y: 0.07 - 0.02 * Double(index), width: 0.3, height: 0.02)
      }
      let title = OfflineTextLine(text: "Fire", confidence: 1, x: 0.1, y: 0.92, width: 0.3, height: 0.04)
      let pictures = Dictionary(uniqueKeysWithValues: zip(rows.map(\.id), scores ?? rows.map { _ in 0.9 }))
      return try OfflineChooser(catalog: rows, normalizer: OfflineTestSupport.normalizer()).choose(
        search: OfflineSearchResult(top: rows, scores: pictures),
        text: OfflineText(full: [title] + lines + print), listMark: { nil }, dateStamp: dateStamp,
        planeswalkerStamp: planeswalkerStamp ?? { symbol })
    }

    /// A 488 by 680 card with the symbol at its printed place, `shift` pixels too high.
    private func card(contrast: Double, shift: Int = 0) -> OfflinePixels {
      var gray = [Double](repeating: 128, count: 488 * 680)
      for (index, value) in OfflineArtStamp.template.enumerated() {
        let column = 399 + index % OfflineArtStamp.width
        let row = 296 + index / OfflineArtStamp.width - shift
        gray[row * 488 + column] += contrast * (Double(value) - 128)
      }
      let rgba = gray.flatMap { value -> [UInt8] in
        let byte = UInt8(min(max(value, 0), 255))
        return [byte, byte, byte, 255]
      }
      return OfflinePixels(rgba: rgba, width: 488, height: 680)
    }
  }
#endif
