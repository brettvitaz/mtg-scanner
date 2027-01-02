#if DEBUG
  import UIKit
  import XCTest
  @testable import MTGScannerKit

  final class OfflineFoilStarTests: XCTestCase {
    // MARK: - Finding the star

    func testStarIsFoundOnlyWhereItIsPrinted() throws {
      XCTAssertGreaterThan(try XCTUnwrap(OfflineFoilStar.score(card(starX: 0.2))), 0.8)
      XCTAssertLessThan(try XCTUnwrap(OfflineFoilStar.score(card(starX: 0.6))), OfflineFoilStar.absent)
      XCTAssertLessThan(try XCTUnwrap(OfflineFoilStar.score(card(starX: nil))), OfflineFoilStar.absent)
      XCTAssertNil(try OfflineFoilStar.score(OfflinePixels(rgba: [], width: 1020, height: 729)))
    }

    private func card(starX: Double?) -> OfflinePixels {
      var rgba = [UInt8](repeating: 100, count: 729 * 1020 * 4)
      let side = OfflineFoilStar.side
      for (index, value) in OfflineFoilStar.template.enumerated() {
        guard let starX else { break }
        let left = Int(starX * 729) - side / 2, top = Int(0.875 * 1020) - side / 2
        let start = ((top + index / side) * 729 + left + index % side) * 4
        for channel in 0..<3 { rgba[start + channel] = value }
      }
      return OfflinePixels(rgba: rgba, width: 729, height: 1020)
    }

    func testRealCornersAreToldApart() throws {
      XCTAssertGreaterThan(try XCTUnwrap(OfflineFoilStar.score(card(corner: Corner.star))), OfflineFoilStar.seen)
      XCTAssertLessThan(try XCTUnwrap(OfflineFoilStar.score(card(corner: Corner.plain))), OfflineFoilStar.absent)
      XCTAssertLessThan(try XCTUnwrap(OfflineFoilStar.score(card(corner: Corner.newFrame))), OfflineFoilStar.absent)
    }

    private func card(corner: String) throws -> OfflinePixels {
      // The app's own decoder is missing from a clean checkout, so read the picture with UIKit.
      let image = try XCTUnwrap(Data(base64Encoded: corner).flatMap(UIImage.init)?.cgImage)
      var gray = [UInt8](repeating: 0, count: image.width * image.height)
      let context = try XCTUnwrap(CGContext(
        data: &gray, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      var rgba = [UInt8](repeating: 100, count: 729 * 1020 * 4)
      for (index, value) in gray.enumerated() {
        let start = ((810 + index / image.width) * 729 + 80 + index % image.width) * 4
        for channel in 0..<3 { rgba[start + channel] = value }
      }
      return OfflinePixels(rgba: rgba, width: 729, height: 1020)
    }

    // MARK: - Choosing the printing

    func testAStarSelectsTheFoilPromoOverItsLookalike() throws {
      let choice = try choose([ordinary, promo], star: 0.9)
      XCTAssertEqual(choice.row.id, "promo")
      XCTAssertTrue(choice.confident)
      XCTAssertEqual(choice.foil, true)
      XCTAssertFalse(choice.isFoilAssumed, "The star shows it")
      XCTAssertEqual(choice.foilStar, 0.9)
    }

    func testWithoutAStarTheOrdinaryLookalikeStaysSure() throws {
      let choice = try choose([ordinary, promo], star: 0.3)
      XCTAssertEqual(choice.row.id, "ordinary")
      XCTAssertTrue(choice.confident)
      XCTAssertEqual(choice.foil, false)
    }

    /// In a tilted or loose crop the star lies outside the searched corner. Positions are from real crops.
    func testAMissingStarMeansNothingWhenTheCropIsTiltedOrLoose() throws {
      let crops: [(title: CGPoint, type: CGPoint?)] = [
        (CGPoint(x: 0.242, y: 0.904), CGPoint(x: 0.164, y: 0.455)),
        (CGPoint(x: 0.109, y: 0.861), CGPoint(x: 0.19, y: 0.409)),
        (CGPoint(x: 0.12, y: 0.903), CGPoint(x: 0.142, y: 0.42)),
        (CGPoint(x: 0.162, y: 0.886), CGPoint(x: 0.162, y: 0.43)),
        (CGPoint(x: 0.12, y: 0.92), nil)
      ]
      for crop in crops {
        XCTAssertFalse(try choose([ordinary, promo], star: 0.15, title: crop.title, type: crop.type).confident)
        XCTAssertEqual(try choose([ordinary, promo], star: 0.9, title: crop.title, type: crop.type).row.id, "promo")
      }
    }

    /// With a little more or less at the bottom the star leaves the searched corner, while the title hardly moves.
    func testAMissingStarMeansNothingWhenTheCropIsTooLongOrTooShort() throws {
      for extra in [0.06, 0.08, -0.04, -0.06] {
        let place = { (y: Double) in CGPoint(x: 0.12, y: (y + extra) / (1 + extra)) }
        let choice = try choose([ordinary, promo], star: 0.15, title: place(0.916), type: place(0.42))
        XCTAssertFalse(choice.confident, "\(extra)")
      }
    }

    func testARulesLineIsNotTakenForTheTypeLine() throws {
      for line in ["Creatures you control get +1/+1", "Creature gains flying.", "Land, destroy target"] {
        XCTAssertFalse(try choose([ordinary, promo], star: 0.15, typeText: line).confident, line)
      }
      for line in ["Creature - Goblin", "Enchant Creature", "Enchantment", "Land", "Legendary Land"] {
        XCTAssertTrue(try choose([ordinary, promo], star: 0.15, typeText: line).confident, line)
      }
    }

    func testAnUnclearStarLeavesLookalikesUncertain() throws {
      for star in [0.47, nil] {
        let choice = try choose([ordinary, promo], star: star)
        XCTAssertFalse(choice.confident)
        XCTAssertEqual(choice.printingMargin, 0)
      }
    }

    func testAnUnclearStarDoesNotMatterWithoutALookalike() throws {
      XCTAssertTrue(try choose([ordinary], star: 0.47).confident)
      XCTAssertTrue(try choose([ordinary, promo], scores: [0.9, 0.7], star: 0.47).confident)
    }

    func testAnUnclearStarDoesNotMatterWhenTheFoilIsFromAnotherYearThanPrinted() throws {
      let later = row("later", set: "7ed", number: "160★", year: 2001, foil: true, foilStar: true)
      let sixth = row("sixth", set: "6ed", number: "160", year: 1999, foil: nil)
      XCTAssertTrue(try choose([sixth, later], star: 0.47, footer: "© 1993-1999 Wizards").confident)
      let unhelpful = [
        "Wizards of the Coast", "© 1993- Wizards", "© 1993-1996 Wizards", "© 1993-1999 Wizards, todos los der",
        "© 1993-1999 Wizards, allerechte vorbehalten", "© 1993-1999 Wizards, los derechos reservados"
      ]
      for footer in unhelpful {
        XCTAssertFalse(try choose([sixth, later], star: 0.47, footer: footer).confident, footer)
      }
    }

    /// A range that starts in 1993 can be cut off after its first year.
    func testAYearBefore1995DoesNotRuleOutAFoil() throws {
      let later = row("later", set: "7ed", number: "160★", year: 2001, foil: true, foilStar: true)
      let first = row("first", set: "2ed", number: "160", year: 1993, foil: nil)
      XCTAssertFalse(try choose([first, later], star: 0.47, footer: "© 1993- Wizards").confident)
    }

    func testAnUnclearStarStillMattersForAFoilFromTheYearAfterThePrintedOne() throws {
      let later = row("later", set: "7ed", number: "160★", year: 2000, foil: true, foilStar: true)
      let sixth = row("sixth", set: "6ed", number: "160", year: 1999, foil: nil)
      XCTAssertFalse(try choose([sixth, later], star: 0.47, footer: "© 1993-1999 Wizards").confident)
    }

    /// The Arena foil of Duress came out in 2000 and prints the year and number of the ordinary card from 1998.
    func testAnUnclearStarStillMattersForAPromoFromTwoYearsAfterThePrintedOne() throws {
      let saga = row("saga", set: "usg", number: "132", year: 1998, foil: nil)
      for (year, isSure) in [(2000, false), (2001, true)] {
        let arena = row("arena", set: "pal00", number: "2", year: year, promo: true, foil: true, foilStar: true)
        let choice = try choose([saga, arena], scores: [0.9, 0.95], star: 0.47, footer: "© 1993-1998 Wizards 132/350")
        XCTAssertEqual(choice.row.id, "saga")
        XCTAssertEqual(choice.confident, isSure, "\(year)")
      }
    }

    func testAMissingStarDoesNotRuleOutAFoilThatNeverHadOne() throws {
      let newFrame = row("newFrame", set: "8ed", number: "160★", year: 2003, foil: true)
      let plain = row("plain", set: "8ed", number: "160", year: 2003, foil: false)
      let missing = try choose([newFrame, plain], scores: [0.97, 0.9], star: 0.2)
      let unread = try choose([newFrame, plain], scores: [0.97, 0.9], star: nil)
      XCTAssertEqual(missing.row.id, unread.row.id)
      XCTAssertEqual(missing.printingMargin, unread.printingMargin)
    }

    func testAMissingStarNeverBeatsAPrintedCode() throws {
      let coded = row("coded", set: "f03", number: "12", year: 2003, foil: true, foilStar: true)
      let choice = try choose([ordinary, coded], star: 0.2, footer: "Inc. 12/12 F03")
      XCTAssertEqual(choice.row.id, "coded")
      XCTAssertTrue(choice.confident)
    }

    func testAMissingStarDoesNotPickACardWithADifferentPicture() throws {
      let choice = try choose([promo, ordinary], scores: [0.95, 0.75], star: 0.2, footer: "Wizards")
      XCTAssertEqual(choice.row.id, "promo")
      XCTAssertFalse(choice.confident)
    }

    /// Such as Dominaria Remastered 360, which shares its name and picture with Odyssey 290.
    func testAStarDoesNotRuleOutANewerOldFrameFoil() throws {
      let odyssey = row("odyssey", set: "ody", number: "290", year: 2001, foil: nil, foilStar: true)
      let newer = row("newer", set: "dmr", number: "360", year: 2023, foil: nil, mayHaveFoilStar: true)
      let read = try choose([odyssey, newer], star: 0.9, footer: "© 2023 Wizards of the Coast 360/261")
      XCTAssertEqual(read.row.id, "newer")
      XCTAssertTrue(read.confident)
      XCTAssertEqual(read.foil, true)

      let original = try choose([odyssey, newer], star: 0.9, footer: "© 1993-2001 Wizards of the Coast 290/350")
      XCTAssertEqual(original.row.id, "odyssey")
      XCTAssertTrue(original.confident)

      XCTAssertFalse(try choose([odyssey, newer], star: 0.9, footer: "Wizards").confident)
    }

    func testAMissingStarDoesNotRuleOutAFoilThatMayHaveOne() throws {
      let newer = row("newer", set: "sld", number: "9", year: 2024, foil: true, mayHaveFoilStar: true)
      let choice = try choose([newer, promo], star: 0.2, footer: "© 2024 Wizards of the Coast 9")
      XCTAssertEqual(choice.row.id, "newer")
    }

    func testAStarBesideAPrintedCodeMarksANewerOldFrameFoil() throws {
      let newer = row("newer", set: "dmr", number: "360", year: 2023, foil: nil, mayHaveFoilStar: true)
      let odyssey = row("odyssey", set: "ody", number: "290", year: 2001, foil: nil, foilStar: true)
      XCTAssertEqual(try choose([newer, odyssey], star: 0.9, footer: "360/261 DMR").foil, true)
    }

    func testAStarOnACardNeverSoldAsFoilLeavesItUncertain() throws {
      let choice = try choose([ordinary], star: 0.9)
      XCTAssertFalse(choice.confident)
      XCTAssertNil(choice.foil)
    }

    func testAStarCountsWhenAnOlderCardLooksClosest() throws {
      let old = row("old", set: "4ed", number: "1", year: 1995, foil: false)
      XCTAssertEqual(try choose([old, promo], star: 0.9, footer: "Wizards").row.id, "promo")
    }

    func testAStarCannotTellAnOrdinaryFoilFromAFoilPromo() throws {
      let set = row("set", set: "mmq", number: "160", year: 1999, foil: nil, foilStar: true)
      let choice = try choose([set, promo], star: 0.9)
      XCTAssertEqual(choice.row.id, "set")
      XCTAssertFalse(choice.confident)
      XCTAssertEqual(choice.foil, true)
    }

    func testAStarMarksACardSoldInBothFinishesAsFoil() throws {
      let both = row("both", set: "inv", number: "20", year: 2000, foil: nil, foilStar: true)
      XCTAssertEqual(try choose([both], star: 0.9).foil, true)
      XCTAssertNil(try choose([both], star: 0.2).foil)
    }

    func testOtherYearsAreNotChecked() throws {
      let modern = row("modern", set: "m19", number: "20", year: 2018, foil: nil)
      let choice = try OfflineChooser(catalog: [modern], normalizer: OfflineTestSupport.normalizer()).choose(
        search: OfflineSearchResult(top: [modern], scores: ["modern": 0.9]), text: text("Wizards"), listMark: { nil },
        foilStar: { XCTFail("No star is printed there"); return 0.9 })
      XCTAssertNil(choice.foil)
      XCTAssertNil(choice.foilStar)
    }

    // MARK: - Card data

    func testCardDataSaysWhichPrintingsCarryTheStar() throws {
      let row = { (field: String) in
        let json = #"{"id":"a","name":"Terror","set":"fnm","collector_number":"2","artist":"","year":2000,"#
          + #""promo":true,"odd":false,"foil":true\#(field)}"#
        return try JSONDecoder().decode(OfflineCatalogRow.self, from: Data(json.utf8))
      }
      XCTAssertEqual(try row(#","foil_star":true"#).foilStar, true)
      XCTAssertNil(try row("").foilStar)
      XCTAssertEqual(try row(#","may_have_foil_star":true"#).mayHaveFoilStar, true)
      XCTAssertNil(try row("").mayHaveFoilStar)
    }

    // MARK: - Helpers

    private var ordinary: OfflineCatalogRow { row("ordinary", set: "6ed", number: "160", year: 1999, foil: false) }
    private var promo: OfflineCatalogRow {
      row("promo", set: "fnm", number: "2", year: 2000, foil: true, foilStar: true)
    }

    /// `title` and `type` are the left ends of those lines, as Vision measures them from the lower left.
    private func text(
      _ footer: String, title: CGPoint = CGPoint(x: 0.12, y: 0.916), type: CGPoint? = CGPoint(x: 0.12, y: 0.42),
      typeText: String = "Instant"
    ) -> OfflineText {
      let line = { (text: String, left: CGPoint) in
        OfflineTextLine(text: text, confidence: 1, x: left.x, y: left.y - 0.02, width: 0.4, height: 0.04)
      }
      return OfflineText(full: [line("terror", title)] + [type.map { line(typeText, $0) }].compactMap { $0 } + [
        OfflineTextLine(text: footer, confidence: 1, x: 0.3, y: 0.05, width: 0.4, height: 0.02)
      ])
    }

    /// By default the footer shows the ordinary card's number and year, which the promo copies.
    private func choose(
      _ rows: [OfflineCatalogRow], scores: [Float] = [0.9, 0.89], star: Double?,
      footer: String = "© 1993-1999 Wizards 160/350", title: CGPoint = CGPoint(x: 0.12, y: 0.916),
      type: CGPoint? = CGPoint(x: 0.12, y: 0.42), typeText: String = "Instant"
    ) throws -> OfflineChoice {
      try OfflineChooser(catalog: rows, normalizer: OfflineTestSupport.normalizer()).choose(
        search: OfflineSearchResult(top: rows, scores: Dictionary(uniqueKeysWithValues: zip(rows.map(\.id), scores))),
        text: text(footer, title: title, type: type, typeText: typeText), listMark: { nil }, foilStar: { star })
    }

    private func row(
      _ id: String, set: String, number: String, year: Int, promo: Bool = false, foil: Bool?,
      foilStar: Bool? = nil, mayHaveFoilStar: Bool? = nil
    ) -> OfflineCatalogRow {
      OfflineCatalogRow(
        id: id, name: "terror", set: set, collectorNumber: number, artist: "", year: year, promo: promo, odd: false,
        foil: foil, foilStar: foilStar, mayHaveFoilStar: mayHaveFoilStar)
    }
  }

  /// Gray lower left corners cut from scans of real cards, 140 by 160 pixels at a card height of 1020.
  private enum Corner {
    static let star = """
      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
      """
    static let plain = """
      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
      """
    static let newFrame = """
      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
      """
  }
#endif
