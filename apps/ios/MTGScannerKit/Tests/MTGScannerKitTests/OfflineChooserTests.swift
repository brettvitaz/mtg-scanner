#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflineChooserTests: XCTestCase {
    private var normalizer: OfflineNormalizer!

    override func setUpWithError() throws {
      normalizer = try OfflineTestSupport.normalizer()
    }

    // MARK: - Footer

    func testFooterReadsSpacedSetNumberAndYear() {
      let footer = footer([
        line("280/269 P", y: 0.06), line("D O M • EN Artist", y: 0.03),
        line("™ & © 2018 Wizards of the Coast", x: 0.6, y: 0.03)
      ])
      XCTAssertEqual(footer.sets, ["dom"])
      XCTAssertEqual(footer.numbers, ["280"])
      XCTAssertEqual(footer.years, [2018])
    }

    func testFooterIgnoresUnknownSetsStatsAndYearsAsNumbers() {
      let footer = footer([line("ZZZ • EN", y: 0.03), line("2/2", y: 0.06), line("2018", y: 0.03)])
      XCTAssertTrue(footer.sets.isEmpty)
      XCTAssertTrue(footer.numbers.isEmpty)
      XCTAssertTrue(footer.years.isEmpty)
    }

    func testFooterDropsLeadingZerosAndIgnoresLinesAboveTheFooter() {
      XCTAssertEqual(footer([line("007/249 U", y: 0.05)]).numbers, ["7"])
      XCTAssertTrue(footer([line("007/249 U", y: 0.4)]).numbers.isEmpty)
    }

    func testPromoCodeAfterAShortNumberIsRead() {
      let promo = footer([line("™ & © 1993-2011 Wizards of the Coast LLC 8/12 F11", y: 0.04)])
      XCTAssertEqual(promo.sets, ["f11"])
      XCTAssertEqual(promo.numbers, ["8"])
      XCTAssertEqual(footer([line("Inc. 10/12 FO6", y: 0.04)]).sets, ["f06"], "An O can pass for a zero")
      XCTAssertEqual(footer([line("Inc. 12/12 F06", y: 0.4)]).numbers, ["12"], "Split cards print it sideways")
    }

    func testShortNumbersWithoutAKnownPromoCodeAreIgnored() {
      XCTAssertTrue(footer([line("LLC 8/12", y: 0.04), line("8/12 F99", y: 0.04)]).numbers.isEmpty)
    }

    func testCornerIsHiddenWhenTheCropCutsThroughTheCollectorLine() {
      XCTAssertTrue(footer([line("078/351 U", y: 0.05)]).showsCorner)
      XCTAssertFalse(footer([line("078/351 U", y: 0.005)]).showsCorner)
      XCTAssertFalse(footer([]).showsCorner)
    }

    // MARK: - Finish

    func testStarBesideTheSetCodeMeansFoilAndADotMeansNonfoil() {
      XCTAssertEqual(footer([line("M19 * EN ARTIST", y: 0.03)]).foil, true)
      XCTAssertEqual(footer([line("M19★EN", y: 0.03)]).foil, true)
      XCTAssertEqual(footer([line("M19 • EN", y: 0.03)]).foil, false)
    }

    func testFinishIsUnknownWithoutAClearMarkOrAKnownSet() {
      XCTAssertNil(footer([line("M19 EN", y: 0.03)]).foil)
      XCTAssertNil(footer([line("ZZZ * EN", y: 0.03)]).foil)
      XCTAssertNil(footer([line("© 2001 Wizards", y: 0.03)]).foil)
    }

    func testAStarInEitherReadingOfTheFooterWins() {
      XCTAssertEqual(footer([line("M19 • EN", y: 0.03), line("M19 * EN", y: 0.03)]).foil, true)
      XCTAssertEqual(footer([line("M19 * EN", y: 0.03), line("M19 • EN", y: 0.03)]).foil, true)
    }

    func testAPrintingSoldInOneFinishOverridesThePrintedMark() throws {
      let star = [line("M19 * EN", y: 0.03)]
      let finish = { (printing: Bool?, footer: [OfflineTextLine]) in
        let rows = [self.row("a", set: "m19", number: "1", foil: printing)]
        return try self.choose(rows, scores: [0.9], footer: footer).foil
      }
      XCTAssertEqual(try finish(false, star), false)
      XCTAssertEqual(try finish(true, []), true)
      XCTAssertEqual(try finish(nil, star), true)
      XCTAssertNil(try finish(nil, []))
    }

    func testAnUnsurePrintingOnlySettlesTheFinishWhenItOnlyComesInFoil() throws {
      let finish = { (printing: Bool?) in
        let rows = ["dom", "m19"].map { self.row($0, set: $0, number: "10", foil: printing) }
        let choice = try self.choose(rows, scores: [0.9, 0.89], footer: [])
        XCTAssertFalse(choice.confident)
        return choice.foil
      }
      XCTAssertEqual(try finish(true), true, "A saved card has to exist")
      XCTAssertNil(try finish(false), "The card can be a foil of another printing")
      XCTAssertNil(try finish(nil))
    }

    func testFoilIsAssumedOnlyWhenNothingOnTheCardShowsIt() throws {
      let rows = ["dom", "m19"].map { row($0, set: $0, number: "10", foil: true) }
      XCTAssertTrue(try choose(rows, scores: [0.9, 0.89], footer: []).isFoilAssumed)
      XCTAssertTrue(try choose([rows[0]], scores: [0.9], footer: []).isFoilAssumed, "A sure guess can be wrong too")
      let marked = try choose(rows, scores: [0.9, 0.89], footer: [line("M19 * EN", y: 0.03)])
      XCTAssertEqual(marked.foil, true)
      XCTAssertFalse(marked.isFoilAssumed)
      let both = ["dom", "m19"].map { row($0, set: $0, number: "10") }
      XCTAssertFalse(try choose(both, scores: [0.9, 0.89], footer: []).isFoilAssumed)
    }

    func testACardThatIsNotInTheDataDoesNotTakeTheFinishOfItsGuess() throws {
      let rows = ["dom", "m19"].map { row($0, set: $0, number: "10", foil: true) }
      let choice = try choose(rows, scores: [0.68, 0.67], footer: [])
      XCTAssertEqual(choice.verdict, .unlisted)
      XCTAssertNil(choice.foil)
      XCTAssertFalse(choice.isFoilAssumed)
    }

    // MARK: - Landing

    func testACardLyingOverAnotherIsCovered() throws {
      XCTAssertTrue(try covered([title("storm crow", x: 0.2, y: 0.92), title("wind drake", x: 0.21, y: 0.8)]))
    }

    func testNamesPrintedInTheTypeLineOrTextBoxDoNotCoverACard() throws {
      XCTAssertFalse(try covered([title("storm crow", x: 0.1, y: 0.92), title("wind drake", x: 0.1, y: 0.62)]))
      XCTAssertFalse(try covered([title("storm crow", x: 0.1, y: 0.92), title("wind drake", x: 0.4, y: 0.8)]))
    }

    func testAnUnsureIndentedCardThatMatchesPoorlyIsCovered() throws {
      XCTAssertTrue(try covered([title("storm crow", x: 0.23, y: 0.92)], score: 0.82))
    }

    func testAnIndentedTitleAloneDoesNotRejectAGoodScan() throws {
      let indented = [title("storm crow", x: 0.23, y: 0.92)]
      XCTAssertFalse(try covered(indented, score: 0.93))
      let code = [line("020/280 C", y: 0.06), line("M19 • EN", y: 0.03)]
      XCTAssertFalse(try covered(indented, score: 0.82, footer: code))
      XCTAssertFalse(try covered([title("storm crow", x: 0.4, y: 0.92)], score: 0.82))
      XCTAssertFalse(try covered([title("storm crow", x: 0.1, y: 0.92)], score: 0.82))
    }

    func testAPoorMatchWithAReadableNameIsNotInTheCardData() throws {
      let name = [title("storm crow", x: 0.1, y: 0.92)]
      XCTAssertEqual(try landing(name, score: 0.67).verdict, .unlisted)
      XCTAssertEqual(try landing(name, score: 0.79).verdict, .match, "Foreign printings match about this well")
    }

    func testAPoorMatchWithoutANameShowsNothing() throws {
      XCTAssertEqual(try landing([], score: 0.67).verdict, .nothing)
    }

    func testAPrintedCodeOutweighsAPoorMatch() throws {
      let code = [line("020/280 C", y: 0.06), line("M19 • EN", y: 0.03)]
      XCTAssertEqual(
        try landing([title("storm crow", x: 0.1, y: 0.92)], score: 0.7, footer: code).verdict, .match)
    }

    // MARK: - Title

    func testTitleToleratesWrongLettersAndTrailingSymbols() throws {
      let index = OfflineTitleIndex(names: ["storm crow": ["storm crow"]], normalizer: normalizer)
      XCTAssertEqual(index.matches("storm crow"), ["storm crow": 1])
      XCTAssertEqual(try XCTUnwrap(index.matches("storm crew")["storm crow"]), 0.9, accuracy: 1e-9)
      XCTAssertEqual(try XCTUnwrap(index.matches("storm crow o")["storm crow"]), 0.97, accuracy: 1e-9)
      XCTAssertTrue(index.matches("draw a card").isEmpty)
    }

    // MARK: - Printing

    func testPrintedCodeOutweighsACloserImage() throws {
      let rows = [row("a", set: "dom", number: "10"), row("b", set: "m19", number: "20")]
      let choice = try choose(
        rows, scores: [0.9, 0.85], footer: [line("020/280 C", y: 0.06), line("M19 • EN", y: 0.03)])
      XCTAssertEqual(choice.row.id, "b")
      XCTAssertTrue(choice.confident)
    }

    func testCopyrightYearSeparatesPrintingsWithoutACode() throws {
      let rows = [row("a", set: "8ed", number: "10", year: 2003), row("b", set: "7ed", number: "20", year: 2001)]
      let choice = try choose(rows, scores: [0.9, 0.89], footer: [line("© 1993-2001 Wizards", y: 0.03)])
      XCTAssertEqual(choice.row.id, "b")
    }

    func testSimilarPrintingsWithoutPrintedEvidenceAreNotConfident() throws {
      let rows = [row("a", set: "dom", number: "10"), row("b", set: "m19", number: "20")]
      XCTAssertFalse(try choose(rows, scores: [0.9, 0.89], footer: []).confident)
    }

    func testPrintedCodeIdentifiesANameMissingFromTheImageMatches() throws {
      let rows = [
        row("a", name: "storm crow", set: "dom", number: "10"),
        row("b", name: "wind drake", set: "m19", number: "20")
      ]
      let choice = try choose(
        rows, scores: [0.9, 0.85], top: 1, title: nil,
        footer: [line("020/280 C", y: 0.06), line("M19 • EN", y: 0.03)])
      XCTAssertEqual(choice.row.id, "b")
    }

    // MARK: - List reprints

    func testListMarkSelectsTheReprint() throws {
      let choice = try chooseBetweenListTwins(mark: 0.96, numberY: 0.06)
      XCTAssertEqual(choice.row.id, "list")
      XCTAssertTrue(choice.confident)
    }

    func testAnUnclearMarkInALooseCropIsNeverConfident() throws {
      let unclear = try chooseBetweenListTwins(mark: 0.87, isLoose: true, numberY: 0.06)
      XCTAssertEqual(unclear.row.id, "list")
      XCTAssertFalse(unclear.confident)
      XCTAssertTrue(try chooseBetweenListTwins(mark: 0.91, isLoose: true, numberY: 0.06).confident)
      XCTAssertTrue(try chooseBetweenListTwins(mark: 0.87, numberY: 0.06).confident)
    }

    func testMissingListMarkSelectsTheOriginal() throws {
      let choice = try chooseBetweenListTwins(mark: 0.6, numberY: 0.06)
      XCTAssertEqual(choice.row.id, "original")
      XCTAssertTrue(choice.confident)
    }

    func testCroppedListCornerIsNeverConfident() throws {
      XCTAssertFalse(try chooseBetweenListTwins(mark: 0.6, numberY: 0.005).confident)
    }

    /// The mark stands left of the small print, so a crop cuts it off first.
    func testTheListCornerIsMissingWhenTheCropCutsOffTheLeftEdge() {
      let number = line("158/280 C", x: 0.06, y: 0.04)
      XCTAssertTrue(footer([number, line("Storm Crow", x: 0.075, y: 0.9)]).showsCorner)
      XCTAssertFalse(footer([number, line("Storm Crow", x: 0.05, y: 0.9)]).showsCorner)
      XCTAssertFalse(footer([number, line("Storm Crow", x: 0.08, y: 0.9), line("Flying", x: 0.05, y: 0.3)]).showsCorner)
      // The name of a split card's first half stands sideways above the small print.
      let name = OfflineTextLine(text: "Fire", confidence: 1, x: 0.05, y: 0.1, width: 0.05, height: 0.07)
      XCTAssertFalse(footer([number, name]).showsCorner)
      // Very short text is often a misread part of the border.
      XCTAssertTrue(footer([number, line("Storm Crow", x: 0.08, y: 0.9), line("1", x: 0.01, y: 0.5)]).showsCorner)
    }

    /// Glare can hide everything but the small print.
    func testTheListCornerIsMissingWhenTheSmallPrintItselfIsCutOff() {
      XCTAssertTrue(footer([line("158/280 C", x: 0.06, y: 0.04)]).showsCorner)
      let cut = [line("020/280 C", x: 0.01, y: 0.05), line("M19 • EN", x: 0.01, y: 0.03)]
      XCTAssertFalse(footer(cut).showsCorner)
      XCTAssertFalse(footer(cut + [line("Opt", x: 0.02, y: 0.9)]).showsCorner)
    }

    /// Before 2015 the small print stood higher than the mark's lower edge.
    func testTheListCornerNeedsMoreRoomBelowOldSmallPrint() {
      let old = "™ & © 1993-2011 Wizards of the Coast LLC 1/155"
      XCTAssertTrue(footer([line(old, y: 0.03)]).showsCorner)
      XCTAssertFalse(footer([line(old, y: 0.015)]).showsCorner)
      XCTAssertTrue(footer([line("078/351 U", y: 0.04), line("DOM • EN", y: 0.015)]).showsCorner)
    }

    func testListMarkIsNotMeasuredWithoutAListTwin() throws {
      let rows = [row("a", set: "dom", number: "10")]
      _ = try choose(rows, scores: [0.9], footer: []) {
        XCTFail("No List twin exists")
        return nil
      }
    }

    // MARK: - Helpers

    private func chooseBetweenListTwins(
      mark: Double, isLoose: Bool = false, numberY: Double
    ) throws -> OfflineChoice {
      let rows = [row("original", set: "m19", number: "20"), row("list", set: "plst", number: "M19-20")]
      let footer = [line("020/280 C", y: numberY), line("M19 • EN", y: numberY)]
      return try choose(rows, scores: [0.9, 0.9], footer: footer) { .init(score: mark, isLoose: isLoose) }
    }

    /// Two similar printings keep the result unsure unless the footer separates them.
    private func covered(
      _ titles: [OfflineTextLine], score: Float = 0.93, footer: [OfflineTextLine] = []
    ) throws -> Bool {
      try landing(titles, score: score, footer: footer).verdict == .covered
    }

    private func landing(
      _ titles: [OfflineTextLine], score: Float, footer: [OfflineTextLine] = []
    ) throws -> OfflineChoice {
      let rows = [
        row("a", set: "m19", number: "20"), row("b", set: "dom", number: "10"),
        row("c", name: "wind drake", set: "dom", number: "30")
      ]
      let search = OfflineSearchResult(top: rows, scores: ["a": score, "b": score, "c": score - 0.3])
      return try OfflineChooser(catalog: rows, normalizer: normalizer).choose(
        search: search, text: OfflineText(full: titles + footer), listMark: { nil })
    }

    private func title(_ text: String, x: Double, y: Double) -> OfflineTextLine {
      OfflineTextLine(text: text, confidence: 1, x: x, y: y, width: 0.2, height: 0.03)
    }

    private func choose(
      _ rows: [OfflineCatalogRow], scores: [Float], top: Int = 20, title: String? = "storm crow",
      footer: [OfflineTextLine], listMark: () throws -> OfflineListMark.Reading? = { nil }
    ) throws -> OfflineChoice {
      let titleLines = title.map {
        [OfflineTextLine(text: $0, confidence: 1, x: 0.1, y: 0.9, width: 0.4, height: 0.04)]
      } ?? []
      let search = OfflineSearchResult(
        top: Array(rows.prefix(top)), scores: Dictionary(uniqueKeysWithValues: zip(rows.map(\.id), scores)))
      return try OfflineChooser(catalog: rows, normalizer: normalizer).choose(
        search: search, text: OfflineText(full: titleLines + footer), listMark: listMark)
    }

    private func footer(_ lines: [OfflineTextLine]) -> OfflineFooter {
      OfflineFooter(lines, validSets: ["dom", "m19", "f06", "f11"], normalizer: normalizer)
    }

    private func line(_ text: String, x: Double = 0.08, y: Double) -> OfflineTextLine {
      OfflineTextLine(text: text, confidence: 1, x: x, y: y, width: 0.3, height: 0.02)
    }

    private func row(
      _ id: String, name: String = "storm crow", set: String, number: String, year: Int = 2018, foil: Bool? = nil
    ) -> OfflineCatalogRow {
      OfflineCatalogRow(
        id: id, name: name, set: set, collectorNumber: number, artist: "", year: year, promo: false, odd: false,
        foil: foil)
    }
  }

  enum OfflineTestSupport {
    /// Lowercase letters, digits and spaces pass through and a line break becomes a space; everything else is removed.
    static func normalizer() throws -> OfflineNormalizer {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
      defer { try? FileManager.default.removeItem(at: url) }
      let table = #"{"mapping":{"10":" ","32":" "},"casefold":{"77":"m"},"identity_ranges":[[48,57],[97,122]]}"#
      try Data(table.utf8).write(to: url)
      return try OfflineNormalizer(url: url)
    }
  }
#endif
