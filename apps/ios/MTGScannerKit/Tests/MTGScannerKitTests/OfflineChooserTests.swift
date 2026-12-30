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

    func testCornerIsHiddenWhenTheCropCutsThroughTheCollectorLine() {
      XCTAssertTrue(footer([line("078/351 U", y: 0.05)]).showsCorner)
      XCTAssertFalse(footer([line("078/351 U", y: 0.005)]).showsCorner)
      XCTAssertFalse(footer([]).showsCorner)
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

    func testMissingListMarkSelectsTheOriginal() throws {
      let choice = try chooseBetweenListTwins(mark: 0.6, numberY: 0.06)
      XCTAssertEqual(choice.row.id, "original")
      XCTAssertTrue(choice.confident)
    }

    func testCroppedListCornerIsNeverConfident() throws {
      XCTAssertFalse(try chooseBetweenListTwins(mark: 0.6, numberY: 0.005).confident)
    }

    func testListMarkIsNotMeasuredWithoutAListTwin() throws {
      let rows = [row("a", set: "dom", number: "10")]
      _ = try choose(rows, scores: [0.9], footer: []) {
        XCTFail("No List twin exists")
        return nil
      }
    }

    // MARK: - Helpers

    private func chooseBetweenListTwins(mark: Double, numberY: Double) throws -> OfflineChoice {
      let rows = [row("original", set: "m19", number: "20"), row("list", set: "plst", number: "M19-20")]
      let footer = [line("020/280 C", y: numberY), line("M19 • EN", y: numberY)]
      return try choose(rows, scores: [0.9, 0.9], footer: footer) { mark }
    }

    private func choose(
      _ rows: [OfflineCatalogRow], scores: [Float], top: Int = 20, title: String? = "storm crow",
      footer: [OfflineTextLine], listMark: () throws -> Double? = { nil }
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
      OfflineFooter(lines, validSets: ["dom", "m19"], normalizer: normalizer)
    }

    private func line(_ text: String, x: Double = 0.08, y: Double) -> OfflineTextLine {
      OfflineTextLine(text: text, confidence: 1, x: x, y: y, width: 0.3, height: 0.02)
    }

    private func row(
      _ id: String, name: String = "storm crow", set: String, number: String, year: Int = 2018
    ) -> OfflineCatalogRow {
      OfflineCatalogRow(
        id: id, name: name, set: set, collectorNumber: number, artist: "", year: year, promo: false, odd: false)
    }
  }

  enum OfflineTestSupport {
    /// Lowercase letters, digits and spaces pass through; everything else is removed.
    static func normalizer() throws -> OfflineNormalizer {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
      defer { try? FileManager.default.removeItem(at: url) }
      let table = #"{"mapping":{"32":" "},"casefold":{"77":"m"},"identity_ranges":[[48,57],[97,122]]}"#
      try Data(table.utf8).write(to: url)
      return try OfflineNormalizer(url: url)
    }
  }
#endif
