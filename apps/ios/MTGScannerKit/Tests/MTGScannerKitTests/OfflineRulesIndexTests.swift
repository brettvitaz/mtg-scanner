#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflineRulesIndexTests: XCTestCase {
    private var normalizer: OfflineNormalizer!

    override func setUpWithError() throws {
      normalizer = try OfflineTestSupport.normalizer()
    }

    // MARK: - Words

    func testRulesTextFindsItsCard() throws {
      let best = try XCTUnwrap(best(["target creature gets 33", "until end of turn"]))
      XCTAssertEqual(best.key, "giant growth")
      XCTAssertGreaterThan(best.value, 0.6)
    }

    func testACardsOwnNameInItsRulesTextCounts() throws {
      XCTAssertEqual(try XCTUnwrap(best(["shock deals 2 damage to ta", "care or pla"])).key, "shock")
    }

    func testAWrongLetterInALongWordIsTolerated() throws {
      XCTAssertEqual(try XCTUnwrap(best(["prodigai sorcerer deals", "damaqe to target"])).key, "prodigal sorcerer")
    }

    func testFlavorTextDoesNotCountAgainstTheRulesText() throws {
      let rules = ["destroy target creature it cant be", "regenerated"]
      let flavor = ["the wizard gets two", "cards until any shock", "deals growth"]
      let alone = try XCTUnwrap(best(rules)), together = try XCTUnwrap(best(rules + flavor))
      XCTAssertEqual(together.key, "terror")
      XCTAssertEqual(together.value, alone.value, accuracy: 0.001)
    }

    func testLineBreaksInRulesTextSeparateWords() throws {
      let index = OfflineRulesIndex(
        texts: ["wind drake": "flying\nwhen it dies draw", "shock": "deals damage"], normalizer: normalizer)
      XCTAssertGreaterThan(try XCTUnwrap(index.matches(["flying when it dies draw"])["wind drake"]), 0.9)
    }

    func testCommonOrUnknownWordsNameNoCard() {
      XCTAssertNil(best(["target"]))
      XCTAssertNil(best(["qwertz uiopas"]))
      XCTAssertNil(best([]))
    }

    private func best(_ lines: [String]) -> (key: String, value: Double)? {
      OfflineRulesIndex(texts: [
        "giant growth": "target creature gets 33 until end of turn instant giant growth",
        "shock": "shock deals 2 damage to any target instant shock",
        "prodigal sorcerer": "this creature deals 1 damage to any target creature wizard prodigal sorcerer",
        "terror": "destroy target nonartifact nonblack creature it cant be regenerated instant terror",
        "divination": "draw two cards sorcery divination"
      ], normalizer: normalizer).matches(lines).max { $0.value < $1.value }
    }

    // MARK: - Choosing the name

    func testRulesTextOutweighsACloserPictureWhenNoTitleIsReadable() throws {
      let choice = try choose(title: nil, rules: ["shock": 0.7])
      XCTAssertEqual(choice.row.name, "shock")
      XCTAssertFalse(choice.confident, "Rules text names the card but not its printing")
    }

    func testAReadableTitleIsNotCheckedAgainstTheRulesText() throws {
      let choice = try choose(title: "wear") { XCTFail("The title is enough"); return ["shock": 1] }
      XCTAssertEqual(choice.row.name, "wear")
    }

    func testWithoutRulesTextTheClosestPictureStillWins() throws {
      XCTAssertEqual(try choose(title: nil, rules: [:]).row.name, "wear")
    }

    func testAClearRulesTextKeepsACardThatLooksLikeNoPrinting() throws {
      XCTAssertEqual(try choose(title: nil, rules: ["shock": 0.95], score: 0.74).verdict, .unlisted)
      XCTAssertEqual(try choose(title: nil, rules: ["shock": 0.95], score: 0.76).verdict, .match)
    }

    func testAWeakRulesTextDoesNotKeepAPictureThatLooksLikeNoPrinting() throws {
      XCTAssertEqual(try choose(title: nil, rules: ["shock": 0.55], score: 0.74).verdict, .nothing)
      XCTAssertEqual(try choose(title: nil, rules: [:], score: 0.74).verdict, .nothing)
    }

    private func choose(title: String?, rules: [String: Double], score: Float = 0.85) throws -> OfflineChoice {
      try choose(title: title, score: score) { rules }
    }

    private func choose(
      title: String?, score: Float = 0.85, rules: () throws -> [String: Double]
    ) throws -> OfflineChoice {
      let rows = ["wear", "shock"].map {
        OfflineCatalogRow(
          id: $0, name: $0, set: "abc", collectorNumber: "7", artist: "", year: 2020, promo: false, odd: false,
          foil: nil)
      }
      let lines = title.map {
        [OfflineTextLine(text: $0, confidence: 1, x: 0.1, y: 0.9, width: 0.4, height: 0.04)]
      } ?? []
      return try OfflineChooser(catalog: rows, normalizer: normalizer).choose(
        search: OfflineSearchResult(top: [rows[0]], scores: ["wear": score, "shock": score - 0.05]),
        text: OfflineText(full: lines), rules: rules, listMark: { nil })
    }
  }
#endif
