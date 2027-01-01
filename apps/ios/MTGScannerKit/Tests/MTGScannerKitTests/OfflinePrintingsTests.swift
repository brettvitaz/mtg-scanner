#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflinePrintingsTests: XCTestCase {
    private var root = URL(fileURLWithPath: "/")
    private let newer = "d5f5399a-26c6-4ecd-9715-f6440f6958f1"

    override func setUpWithError() throws {
      root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      let rows = [
        row("a", "Teferi's Protection", set: "c17", year: 2017),
        row(newer, "Teferi's Protection", set: "2x2", year: 2022, foil: true),
        row("b", "Fire // Ice", set: "apc", year: 2001), row("c", "Ice Storm", set: "lea", year: 1993)
      ]
      try JSONEncoder().encode(rows).write(to: root.appending(path: "catalog.json"))
      let details = try SQLiteFile(url: root.appending(path: "details.sqlite"))
      try details.run("""
        CREATE TABLE details (id TEXT PRIMARY KEY, set_code TEXT, set_name TEXT, rarity TEXT, type_line TEXT,
          oracle_text TEXT, mana_cost TEXT, power TEXT, toughness TEXT, loyalty TEXT, defense TEXT,
          color_identity TEXT, card_kingdom_url TEXT, card_kingdom_foil_url TEXT);
        INSERT INTO details (id, set_code, set_name) VALUES ('\(newer)', '2X2', 'Double Masters 2022');
        """)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    func testListsPrintingsNewestFirstWithDetailsAndFinish() async throws {
      let found = await OfflinePrintings(root: root).printings(of: "Teferi’s Protection")
      let printings = try XCTUnwrap(found)
      XCTAssertEqual(printings.map(\.setCode), ["2X2", "C17"])
      XCTAssertEqual(printings[0].setName, "Double Masters 2022")
      XCTAssertTrue(printings[0].isFoilOnly)
      XCTAssertFalse(printings[1].isFoilOnly || printings[1].isNonFoilOnly)
    }

    func testFindsATwoFacedCardByEitherFace() async {
      let printings = OfflinePrintings(root: root)
      let byFace = await printings.printings(of: "ice")
      XCTAssertEqual(byFace?.map(\.name), ["Fire // Ice"])
      let names = await printings.names(matching: "ice")
      XCTAssertEqual(names, ["Ice Storm", "Fire // Ice"], "Names starting with the query come first")
    }

    func testUnknownCardsAndMissingDataAreLeftToTheServer() async {
      let unknown = await OfflinePrintings(root: root).printings(of: "Nothing")
      XCTAssertNil(unknown)
      let missing = await OfflinePrintings(root: root.appending(path: "none")).names(matching: "ice")
      XCTAssertNil(missing)
    }

    private func row(_ id: String, _ name: String, set: String, year: Int, foil: Bool? = nil) -> OfflineCatalogRow {
      OfflineCatalogRow(id: id, name: name, set: set, collectorNumber: "1", artist: "", year: year,
                        promo: false, odd: false, foil: foil)
    }
  }
#endif
