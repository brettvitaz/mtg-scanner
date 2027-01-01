#if DEBUG
  import SwiftData
  import XCTest
  @testable import MTGScannerKit

  @MainActor
  final class OfflineCardDetailsTests: XCTestCase {
    private let flail = "d5f5399a-26c6-4ecd-9715-f6440f6958f1"
    private var file = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
      file = FileManager.default.temporaryDirectory.appending(path: "details-\(UUID()).sqlite")
      let database = try SQLiteFile(url: file)
      try database.run("""
        CREATE TABLE details (id TEXT PRIMARY KEY, set_code TEXT, set_name TEXT, rarity TEXT, type_line TEXT,
          oracle_text TEXT, mana_cost TEXT, power TEXT, toughness TEXT, loyalty TEXT, defense TEXT,
          color_identity TEXT, card_kingdom_url TEXT, card_kingdom_foil_url TEXT);
        INSERT INTO details VALUES ('\(flail)', '2X2', 'Double Masters 2022', 'rare', 'Artifact — Equipment',
          'Equip {2}', '{2}', NULL, NULL, NULL, NULL, NULL, 'https://example.com/plain', 'https://example.com/foil');
        """)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: file) }

    func testALocalMatchCarriesTheSameDetailsAsAServerMatch() throws {
      let details = try XCTUnwrap(try OfflineCardDetails.Table(url: file).details(id: flail))
      let item = CollectionItem(from: row.recognizedCard(confident: true, foil: false, details: details))
      XCTAssertEqual(item.edition, "Double Masters 2022")
      XCTAssertEqual(item.setCode, "2X2")
      XCTAssertEqual(item.collectorNumber, "302")
      XCTAssertEqual(item.rarity, "rare")
      XCTAssertEqual(item.typeLine, "Artifact — Equipment")
      XCTAssertEqual(item.oracleText, "Equip {2}")
      XCTAssertEqual(item.manaCost, "{2}")
      XCTAssertEqual(item.cardKingdomUrl, "https://example.com/plain")
      XCTAssertEqual(item.imageUrl, "https://api.scryfall.com/cards/\(flail)?format=image&version=normal")
      XCTAssertEqual(item.setSymbolUrl, "https://svgs.scryfall.io/sets/2x2.svg")
    }

    func testRulesTextsHoldRulesAndTypesOfTheAskedPrintings() throws {
      let table = try OfflineCardDetails.Table(url: file)
      XCTAssertEqual(try table.rulesTexts { $0 == flail }, [flail: "Equip {2} Artifact — Equipment"])
      XCTAssertEqual(try table.rulesTexts { _ in false }, [:])
    }

    func testAnUnsureMatchHasALowerConfidence() {
      let sure = row.recognizedCard(confident: true, foil: nil, details: nil).confidence
      let unsure = row.recognizedCard(confident: false, foil: nil, details: nil).confidence
      XCTAssertGreaterThan(sure, 0.95)
      XCTAssertLessThan(unsure, 0.85, "Shown in orange")
    }

    func testCardsSavedWithoutDetailsAreCompletedOnce() throws {
      let context = try makeContext()
      let saved = CollectionItem(
        title: "Conqueror's Flail", edition: "Unknown", setCode: "2x2", collectorNumber: "302", foil: true,
        scryfallId: flail)
      saved.quantity = 3
      saved.priceRetail = "5.99"
      let edited = CollectionItem(title: "Mine", edition: "My Set", scryfallId: flail)
      let unidentified = CollectionItem(title: "Unknown", edition: "Unknown")
      for item in [saved, edited, unidentified] { context.insert(item) }
      try context.save()
      let table = try OfflineCardDetails.Table(url: file)
      XCTAssertEqual(try OfflineCardDetails.completeSavedCards(in: context, from: table, log: nil), 1)
      XCTAssertEqual(saved.edition, "Double Masters 2022")
      XCTAssertEqual(saved.setCode, "2X2")
      XCTAssertEqual(saved.rarity, "rare")
      XCTAssertEqual(saved.cardKingdomUrl, "https://example.com/foil")
      XCTAssertNotNil(saved.imageUrl)
      XCTAssertTrue(saved.foil)
      XCTAssertEqual(saved.quantity, 3)
      XCTAssertEqual(saved.priceRetail, "5.99")
      XCTAssertEqual(edited.edition, "My Set")
      XCTAssertNil(edited.rarity)
      XCTAssertEqual(unidentified.edition, "Unknown")
      XCTAssertEqual(try OfflineCardDetails.completeSavedCards(in: context, from: table, log: nil), 0)
    }

    func testAnUncertainPrintingStaysMarkedUntilTheCardIsEdited() throws {
      let context = try makeContext()
      let item = CollectionItem(title: "Conqueror's Flail", edition: "Double Masters 2022", scryfallId: flail)
      XCTAssertEqual(item.toRecognizedCard().confidence, 1)
      item.isPrintingUncertain = true
      context.insert(item)
      XCTAssertLessThan(item.toRecognizedCard().confidence, 0.85, "Shown in orange")
      XCTAssertTrue(item.duplicate().isPrintingUncertain)
      XCTAssertTrue(CardItemSnapshot(item).makeItem().isPrintingUncertain)
      XCTAssertTrue(CardEditDraft(card: item.toRecognizedCard()).save(item: item, context: context, merge: false))
      XCTAssertFalse(item.isPrintingUncertain)
    }

    func testEarlierScansTakeTheirUncertaintyFromTheRunLog() throws {
      let runs = FileManager.default.temporaryDirectory.appending(path: "runs-\(UUID())")
      try FileManager.default.createDirectory(at: runs, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: runs) }
      let context = try makeContext()
      var items = [CollectionItem]()
      for (index, confident) in [true, false].enumerated() {
        let jpeg = Data("scan \(index)".utf8)
        try jpeg.write(to: runs.appending(path: "\(index).jpg"))
        try Data(#"{"confident":\#(confident),"name":"x"}"#.utf8).write(to: runs.appending(path: "\(index).json"))
        let item = CollectionItem(title: "Conqueror's Flail", edition: "Unknown", scryfallId: flail)
        item.resultScanJPEG = jpeg
        context.insert(item)
        items.append(item)
      }
      let table = try OfflineCardDetails.Table(url: file)
      try OfflineCardDetails.completeSavedCards(in: context, from: table, log: OfflineRunLog(directory: runs))
      XCTAssertEqual(items.map(\.isPrintingUncertain), [false, true])
    }

    func testLostUncertainMarksComeBackFromTheRunLog() throws {
      let runs = FileManager.default.temporaryDirectory.appending(path: "runs-\(UUID())")
      try FileManager.default.createDirectory(at: runs, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: runs) }
      let context = try makeContext()
      var items = [CollectionItem]()
      for (name, confident, printing) in [("sure", true, flail), ("unsure", false, flail), ("edited", false, "other")] {
        try Data(name.utf8).write(to: runs.appending(path: "\(name).jpg"))
        try Data(#"{"confident":\#(confident),"id":"\#(flail)"}"#.utf8).write(to: runs.appending(path: "\(name).json"))
        let item = CollectionItem(title: name, edition: "Double Masters 2022", scryfallId: printing)
        item.resultScanJPEG = Data(name.utf8)
        context.insert(item)
        items.append(item)
      }
      let log = OfflineRunLog(directory: runs)
      XCTAssertEqual(try OfflineCardDetails.restoreUncertainMarks(in: context, log: log), 1)
      XCTAssertEqual(items.map(\.isPrintingUncertain), [false, true, false])
    }

    private var row: OfflineCatalogRow {
      OfflineCatalogRow(
        id: flail, name: "Conqueror's Flail", set: "2x2", collectorNumber: "302", artist: "", year: 2022,
        promo: false, odd: false, foil: nil)
    }

    private func makeContext() throws -> ModelContext {
      let container = try ModelContainer(
        for: CollectionItem.self, RecognitionFeedbackEvent.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true))
      retained = container
      return container.mainContext
    }

    private var retained: ModelContainer?
  }
#endif
