#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflinePromoStampTests: XCTestCase {
    // MARK: - Finding the stamp

    func testTheStampIsFoundInEitherShadeBehindText() throws {
      for contrast in [0.25, -0.25] {
        let score = try OfflinePromoStamp.score(card(contrast: contrast, hasText: true))
        // The wrong shade alone reaches about 0.5.
        XCTAssertGreaterThan(try XCTUnwrap(score), 0.8)
      }
    }

    func testTextAloneAndAStampElsewhereAreNotTheStamp() throws {
      let text = try OfflinePromoStamp.score(card(contrast: 0, hasText: true))
      XCTAssertLessThan(try XCTUnwrap(text), OfflinePromoStamp.seen)
      let moved = try OfflinePromoStamp.score(card(contrast: 0.25, hasText: false, shift: 60))
      XCTAssertLessThan(try XCTUnwrap(moved), OfflinePromoStamp.seen)
      XCTAssertNil(try OfflinePromoStamp.score(OfflinePixels(rgba: [], width: 880, height: 630)))
    }

    /// A 630 by 880 card with the stamp at its printed place, `shift` pixels too high.
    private func card(contrast: Double, hasText: Bool, shift: Int = 0) -> OfflinePixels {
      var gray = [Double](repeating: 180, count: 630 * 880)
      for (index, value) in OfflinePromoStamp.template.enumerated() {
        let left = 154 + index % OfflinePromoStamp.width * 4
        let top = 584 + index / OfflinePromoStamp.width * 4 - shift
        for row in top..<top + 4 {
          for column in left..<left + 4 { gray[row * 630 + column] += contrast * (Double(value) - 128) }
        }
      }
      if hasText {
        // Dark strokes three pixels wide, in lines like rules text.
        for line in stride(from: 590, to: 730, by: 28) {
          for column in 70..<560 where column % 9 < 3 {
            for row in line..<line + 14 { gray[row * 630 + column] = 30 }
          }
        }
      }
      let rgba = gray.flatMap { value -> [UInt8] in
        let byte = UInt8(min(max(value, 0), 255))
        return [byte, byte, byte, 255]
      }
      return OfflinePixels(rgba: rgba, width: 630, height: 880)
    }

    // MARK: - Which printings carry it

    func testOnlyThePromosWithTheBoxedStampCarryIt() {
      let stamped = [("f03", "8"), ("f03", "12"), ("f04", "1"), ("f07", "5"), ("f10", "12"), ("f11", "3")]
      let others = [("f03", "7"), ("f03", "13"), ("f06", "11a"), ("f11", "4"), ("f12", "1"), ("fnm", "9"), ("apc", "8")]
      XCTAssertEqual(stamped.filter { !row($0.0, number: $0.1).hasPromoStamp }.map(\.0), [])
      XCTAssertEqual(others.filter { row($0.0, number: $0.1).hasPromoStamp }.map(\.0), [])
    }

    // MARK: - Choosing the printing

    func testTheStampSelectsThePromoAndItsFoilFinish() throws {
      let choice = try choose(stamp: 0.6)
      XCTAssertEqual(choice.row.set, "f07")
      XCTAssertTrue(choice.confident)
      XCTAssertEqual(choice.foil, true)
      XCTAssertEqual(choice.promoStamp, 0.6)
    }

    func testWithoutTheStampNothingChanges() throws {
      for stamp in [0.3, nil] {
        let choice = try choose(stamp: stamp)
        XCTAssertEqual(choice.row.set, "apc")
        XCTAssertNil(choice.foil)
      }
    }

    /// Ordinary cards with a busy picture or text reached 0.42 in a trial.
    func testAWeakMatchIsNotTheStamp() throws {
      XCTAssertEqual(try choose(stamp: 0.42).row.set, "apc")
    }

    func testPrintedEvidenceOfTheOrdinaryCardOutweighsTheStamp() throws {
      for footer in ["APC • EN 005/143", "APC • EN", "5/143", "™ & © 2014 Wizards of the Coast"] {
        let choice = try choose(stamp: 0.6, footer: footer)
        XCTAssertEqual(choice.row.set, "apc", footer)
        XCTAssertNil(choice.promoStamp, "Not even read: \(footer)")
      }
    }

    func testThePromosOwnPrintDoesNotRuleItOut() throws {
      for footer in ["6/12 F07", "™ & © 1993-2007 Wizards of the Coast, Inc."] {
        let choice = try choose(stamp: 0.6, footer: footer)
        XCTAssertEqual(choice.row.set, "f07", footer)
        XCTAssertTrue(choice.confident, footer)
      }
    }

    func testAnUnreadNameStaysUnsure() throws {
      let choice = try choose(stamp: 0.6, title: "~~")
      XCTAssertEqual(choice.row.set, "f07")
      XCTAssertFalse(choice.confident)
      XCTAssertEqual(choice.foil, true, "The promo only comes in foil")
    }

    func testAMatchJustOverTheLimitPicksThePromoButStaysUnsure() throws {
      let weak = try choose(stamp: 0.46)
      XCTAssertEqual(weak.row.set, "f07")
      XCTAssertEqual(weak.foil, true)
      XCTAssertFalse(weak.confident)
      let printed = try choose(stamp: 0.46, footer: "6/12 F07")
      XCTAssertEqual(printed.row.set, "f07")
      XCTAssertTrue(printed.confident, "Its own print is enough")
    }

    func testAWeakMatchIsSureOnlyWhenThePromoLeadsClearlyAnyway() throws {
      let rows = [row("f07", number: "6", foil: true), row("apc", number: "5", year: 2001)]
      let year = "™ & © 2007 Wizards of the Coast"
      XCTAssertTrue(try choose(rows, footer: year) { 0.46 }.confident)
      // The same year for both leaves only a small lead.
      let sameYear = [rows[0], row("apc", number: "5")]
      let close = try choose(sameYear, scores: [0.9, 0.8]) { 0.46 }
      XCTAssertEqual(close.row.set, "f07")
      XCTAssertLessThan(close.printingMargin, 1.5)
      XCTAssertFalse(close.confident)
    }

    func testAWeakMatchDoesNotOverruleAMissingStar() throws {
      // An ordinary card whose copyright year was misread as the promo's.
      let rows = [
        row("apc", number: "5", year: 2001), row("f03", number: "12", year: 2003, foil: true, foilStar: true)
      ]
      let footer = "™ & © 2003 Wizards of the Coast"
      for stamp in [nil, 0.46] {
        let choice = try choose(rows, footer: footer, foilStar: { 0.1 }, promoStamp: { stamp })
        XCTAssertFalse(choice.confident && choice.row.set == "f03", "\(stamp ?? 0)")
      }
      XCTAssertTrue(try choose(rows, footer: footer, foilStar: { 0.1 }, promoStamp: { 0.6 }).confident)
    }

    func testAnErrorInTheStampSearchLeavesTheUsualMatching() throws {
      let rows = [row("apc", number: "5"), row("f07", number: "6", foil: true)]
      let choice = try choose(rows) { throw OfflineError.invalidImage }
      XCTAssertEqual(choice.row.set, "apc")
      XCTAssertNil(choice.promoStamp)
    }

    func testALaterYearRulesOutTheStampWhenThePromoRanksFirst() throws {
      let rows = [row("apc", number: "5", year: 2001), row("f07", number: "6", foil: true)]
      let footer = "™ & © 2008 Wizards of the Coast"
      let choice = try choose(rows, footer: footer) { XCTFail("Not even read"); return 0.9 }
      XCTAssertEqual(choice.row.set, "f07")
      XCTAssertFalse(choice.confident)
    }

    func testTheStampIsNotReadWhenNoPrintingCarriesIt() throws {
      let rows = [row("apc", number: "5"), row("dd1", number: "40")]
      let choice = try choose(rows, promoStamp: { XCTFail("No printing carries it"); return 0.9 })
      XCTAssertNil(choice.promoStamp)
    }

    // MARK: - Helpers

    private func choose(stamp: Double?, title: String = "terror", footer: String = "wizards") throws -> OfflineChoice {
      try choose([row("apc", number: "5"), row("f07", number: "6", foil: true)], title: title, footer: footer) { stamp }
    }

    private func choose(
      _ rows: [OfflineCatalogRow], title: String = "terror", footer: String = "wizards",
      scores: [Float] = [0.9, 0.88], foilStar: () throws -> Double? = { nil }, promoStamp: () throws -> Double?
    ) throws -> OfflineChoice {
      let text = OfflineText(full: [
        OfflineTextLine(text: title, confidence: 1, x: 0.1, y: 0.9, width: 0.4, height: 0.04),
        OfflineTextLine(text: footer, confidence: 1, x: 0.1, y: 0.03, width: 0.4, height: 0.02)
      ])
      let scores = Dictionary(uniqueKeysWithValues: zip(rows.map(\.id), scores))
      return try OfflineChooser(catalog: rows, normalizer: OfflineTestSupport.normalizer()).choose(
        search: OfflineSearchResult(top: rows, scores: scores), text: text, listMark: { nil }, foilStar: foilStar,
        promoStamp: promoStamp)
    }

    private func row(
      _ set: String, number: String, year: Int = 2007, foil: Bool? = nil, foilStar: Bool? = nil
    ) -> OfflineCatalogRow {
      OfflineCatalogRow(
        id: set + number, name: "terror", set: set, collectorNumber: number, artist: "", year: year,
        promo: foil == true, odd: false, foil: foil, foilStar: foilStar)
    }
  }
#endif
