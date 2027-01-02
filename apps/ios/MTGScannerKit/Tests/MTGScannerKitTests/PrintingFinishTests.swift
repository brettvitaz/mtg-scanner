import SwiftData
import XCTest
@testable import MTGScannerKit

@MainActor
final class PrintingFinishTests: XCTestCase {
    private var containers: [ModelContainer] = []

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

    // MARK: - Correcting a foil-only guess

    func testAssumedFoilIsNotCarriedToAnotherPrinting() throws {
        for (isAssumed, expected) in [(true, false), (false, true)] {
            let (item, context) = try savedGuess(isFoilAssumed: isAssumed)
            let ordinary = printing("ordinary", finishes: "nonfoil,foil")
            let draft = CardEditDraft(card: item.toRecognizedCard())
            draft.correct(to: ordinary)
            XCTAssertTrue(draft.save(item: item, context: context, merge: false))
            XCTAssertEqual(item.scryfallId, "ordinary")
            XCTAssertEqual(item.foil, expected, "assumed: \(isAssumed)")
            XCTAssertFalse(item.isFoilAssumed, "The person has now chosen")
        }
    }

    func testFoilFromAFoilOnlyCorrectionIsNotCarriedOnEither() throws {
        // The same promo without finishes, with them, and another promo.
        for first in [printing("promo", finishes: nil), printing("promo", finishes: "foil"),
                      printing("other", finishes: "foil")] {
            let (item, context) = try savedGuess(isFoilAssumed: true)
            try correct(item, in: context) { $0.correct(to: first) }
            XCTAssertTrue(item.foil)
            try correct(item, in: context) { $0.correct(to: self.printing("ordinary", finishes: "nonfoil,foil")) }
            XCTAssertFalse(item.foil, "\(first.scryfallId ?? "") \(first.finishes ?? "unknown")")
        }
    }

    func testFoilThatTheCardSearchForcesIsNotCarriedOn() throws {
        let (item, context) = try savedGuess(isFoilAssumed: true)
        try correct(item, in: context) { $0.select(self.printing("other", finishes: "foil"), foil: true) }
        try correct(item, in: context) { $0.correct(to: self.printing("ordinary", finishes: "nonfoil,foil")) }
        XCTAssertFalse(item.foil)
    }

    func testKnownFoilSurvivesAFoilOnlyCorrection() throws {
        let (item, context) = try savedGuess(isFoilAssumed: false)
        try correct(item, in: context) { $0.correct(to: self.printing("other", finishes: "foil")) }
        try correct(item, in: context) { $0.correct(to: self.printing("ordinary", finishes: "nonfoil,foil")) }
        XCTAssertTrue(item.foil)
    }

    private func correct(
        _ item: CollectionItem, in context: ModelContext, _ change: (CardEditDraft) -> Void
    ) throws {
        let draft = CardEditDraft(card: item.toRecognizedCard())
        change(draft)
        XCTAssertTrue(draft.save(item: item, context: context, merge: false))
    }

    func testTheEditorDoesNotCarryAssumedFoilToAnotherPrinting() async throws {
        let item = try savedGuess(isFoilAssumed: true).item
        let draft = CardEditDraft(card: item.toRecognizedCard())
        XCTAssertTrue(draft.isFoil)
        XCTAssertEqual(draft.finishToKeep, .nonFoil)
        await draft.loadFinishes { _, _ in "foil" }
        XCTAssertEqual(draft.finishToKeep, .nonFoil, "The printing is still the guess")
        draft.select(printing("ordinary", finishes: "nonfoil,foil"), foil: true)
        XCTAssertEqual(draft.finishToKeep, .foil, "The person chose foil")
    }

    func testAssumedFoilStaysKnownInCopiesUntilSomeoneChoosesTheFinish() throws {
        let item = try savedGuess(isFoilAssumed: true).item
        XCTAssertTrue(item.duplicate().isFoilAssumed)
        XCTAssertTrue(CardItemSnapshot(item).makeItem().isFoilAssumed)
        item.addCopies(1, of: try savedGuess(isFoilAssumed: true).item)
        XCTAssertTrue(item.isFoilAssumed)
        item.addCopies(1, of: try savedGuess(isFoilAssumed: false).item)
        XCTAssertFalse(item.isFoilAssumed, "One copy is known to be foil")
        let toggled = try savedGuess(isFoilAssumed: true).item
        toggled.toggleFoilUnconditionally()
        toggled.toggleFoilUnconditionally()
        XCTAssertFalse(toggled.isFoilAssumed)
    }

    private func savedGuess(isFoilAssumed: Bool) throws -> (item: CollectionItem, context: ModelContext) {
        let schema = Schema([CollectionItem.self, CardCollection.self, Deck.self, RecognitionFeedbackEvent.self])
        let container = try ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = ModelContext(container)
        var card = RecognizedCard(title: "A", edition: "Promo", foil: true, scryfallId: "promo")
        card.isFoilAssumed = isFoilAssumed
        let item = CollectionItem(from: card)
        context.insert(item)
        return (item, context)
    }

    private func printing(_ id: String, finishes: String?) -> CardPrinting {
        var printing = CardPrinting(card: RecognizedCard(title: "A", edition: "Set", scryfallId: id))
        printing.finishes = finishes
        return printing
    }

    // MARK: - Editor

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
