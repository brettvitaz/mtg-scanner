#if DEBUG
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

    // MARK: - Choosing the printing

    func testAStarSelectsTheFoilPromoOverItsLookalike() throws {
      let choice = try choose(star: 0.9)
      XCTAssertEqual(choice.row.id, "promo")
      XCTAssertTrue(choice.confident)
      XCTAssertEqual(choice.foil, true)
    }

    func testWithoutAStarTheOrdinaryCardStaysSure() throws {
      let choice = try choose(star: 0.3)
      XCTAssertEqual(choice.row.id, "ordinary")
      XCTAssertTrue(choice.confident)
      XCTAssertEqual(choice.foil, false)
    }

    func testAnUnclearStarLeavesLookalikesUncertain() throws {
      for star in [0.47, nil] {
        let choice = try choose(star: star)
        XCTAssertFalse(choice.confident)
        XCTAssertEqual(choice.printingMargin, 0)
      }
    }

    func testAnUnclearStarDoesNotMatterWithoutALookalike() throws {
      XCTAssertTrue(try choose([ordinary], star: 0.47).confident)
      XCTAssertTrue(try choose(scores: [0.9, 0.7], star: 0.47).confident, "The promo looks different")
    }

    func testAStarMarksACardSoldInBothFinishesAsFoil() throws {
      let both = row("both", set: "7ed", number: "20", year: 2001, foil: nil)
      XCTAssertEqual(try choose([both], star: 0.9).foil, true)
      XCTAssertNil(try choose([both], star: 0.47).foil)
    }

    func testOtherYearsAreNotChecked() throws {
      let modern = row("modern", set: "m19", number: "20", year: 2018, foil: nil)
      let choice = try OfflineChooser(catalog: [modern], normalizer: OfflineTestSupport.normalizer()).choose(
        search: OfflineSearchResult(top: [modern], scores: ["modern": 0.9]), text: text, listMark: { nil },
        foilStar: { XCTFail("No star is printed there"); return 0.9 })
      XCTAssertNil(choice.foil)
    }

    // MARK: - Helpers

    private var ordinary: OfflineCatalogRow { row("ordinary", set: "6ed", number: "160", year: 1999, foil: false) }
    private var promo: OfflineCatalogRow { row("promo", set: "fnm", number: "2", year: 2000, foil: true) }

    /// The promo carries the ordinary card's number and year.
    private var text: OfflineText {
      OfflineText(full: [
        OfflineTextLine(text: "terror", confidence: 1, x: 0.1, y: 0.9, width: 0.4, height: 0.04),
        OfflineTextLine(text: "© 1993-1999 Wizards 160/350", confidence: 1, x: 0.3, y: 0.05, width: 0.4, height: 0.02)
      ])
    }

    private func choose(
      _ rows: [OfflineCatalogRow]? = nil, scores: [Float] = [0.9, 0.89], star: Double?
    ) throws -> OfflineChoice {
      let rows = rows ?? [ordinary, promo]
      return try OfflineChooser(catalog: rows, normalizer: OfflineTestSupport.normalizer()).choose(
        search: OfflineSearchResult(top: rows, scores: Dictionary(uniqueKeysWithValues: zip(rows.map(\.id), scores))),
        text: text, listMark: { nil }, foilStar: { star })
    }

    private func row(_ id: String, set: String, number: String, year: Int, foil: Bool?) -> OfflineCatalogRow {
      OfflineCatalogRow(
        id: id, name: "terror", set: set, collectorNumber: number, artist: "", year: year, promo: false, odd: false,
        foil: foil)
    }
  }
#endif
