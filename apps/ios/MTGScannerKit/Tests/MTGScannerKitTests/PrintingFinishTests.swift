import XCTest
@testable import MTGScannerKit

@MainActor
final class PrintingFinishTests: XCTestCase {
    func testASingleFinishIsRecognized() {
        XCTAssertEqual(CardPrinting.onlyFinishIsFoil("foil"), true)
        XCTAssertEqual(CardPrinting.onlyFinishIsFoil("etched"), true)
        XCTAssertEqual(CardPrinting.onlyFinishIsFoil("nonfoil"), false)
        XCTAssertNil(CardPrinting.onlyFinishIsFoil("nonfoil,foil"))
        XCTAssertNil(CardPrinting.onlyFinishIsFoil(nil), "Unknown finishes block nothing")
    }

    func testAListOnlyTogglesToAFinishThatExists() {
        var promo = CardPrinting(card: RecognizedCard(title: "A", edition: "Promo", scryfallId: "promo"))
        promo.finishes = "foil"
        let item = CollectionItem(from: promo, foil: true, quantity: 1)
        XCTAssertFalse(item.canToggleFoil(among: [promo]))
        XCTAssertTrue(item.canToggleFoil(among: []), "An unknown printing blocks nothing")
        item.foil = false
        XCTAssertTrue(item.canToggleFoil(among: [promo]), "A wrong finish can be corrected")
    }

    func testTheEditorCorrectsAFinishThatDoesNotExist() async {
        let draft = CardEditDraft(card: RecognizedCard(title: "A", edition: "Promo", foil: false, scryfallId: "promo"))
        await draft.loadFinishes { _, id in id == "promo" ? "foil" : nil }
        XCTAssertTrue(draft.isFoil)
        XCTAssertTrue(draft.printing.isFoilOnly)
    }

    func testAnEtchedCardStaysFoilInTheEditor() async {
        for (finishes, isFoilOnly) in [("etched,nonfoil", false), ("nonfoil,etched", false), ("etched", true)] {
            let draft = CardEditDraft(card: RecognizedCard(title: "A", edition: "Set", foil: true, scryfallId: "a"))
            await draft.loadFinishes { _, _ in finishes }
            XCTAssertTrue(draft.isFoil, finishes)
            XCTAssertTrue(draft.printing.hasFoil, finishes)
            XCTAssertFalse(draft.printing.isNonFoilOnly, finishes)
            XCTAssertEqual(draft.printing.isFoilOnly, isFoilOnly, finishes)
        }
    }

    func testTheEditorKeepsTheFinishWhenFinishesAreUnknown() async {
        let draft = CardEditDraft(card: RecognizedCard(title: "A", edition: "Promo", foil: true, scryfallId: "promo"))
        await draft.loadFinishes { _, _ in nil }
        XCTAssertTrue(draft.isFoil)
        XCTAssertNil(draft.printing.finishes)
    }
}
