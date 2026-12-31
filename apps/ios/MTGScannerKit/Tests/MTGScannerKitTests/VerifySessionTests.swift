import SwiftData
import XCTest
@testable import MTGScannerKit

@MainActor
final class VerifySessionTests: XCTestCase {
    private struct SaveFailure: Error {}
    private var container: ModelContainer?

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: CollectionItem.self, CardCollection.self, Deck.self, RecognitionFeedbackEvent.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        self.container = container
        return container.mainContext
    }

    private func makeCards(_ titles: [String], in context: ModelContext) throws -> [CollectionItem] {
        let cards = titles.map { CollectionItem(title: $0, edition: "Set") }
        cards.forEach(context.insert)
        try context.save()
        return cards
    }

    private func printing() -> CardPrinting {
        CardPrinting(card: RecognizedCard(title: "A", edition: "Other Set", setCode: "OTH", scryfallId: "other"))
    }

    // MARK: - Order

    func testFollowsTheListAndSkipsDecidedCards() throws {
        let cards = try makeCards(["C", "A", "B"], in: makeContext())
        cards[1].review = .accepted
        XCTAssertEqual(VerifySession(list: cards).cards.map(\.title), ["C", "B"])
    }

    func testStartsAtTheChosenCardEvenWhenItWasDecided() throws {
        let cards = try makeCards(["A", "B", "C", "D"], in: makeContext())
        cards[1].review = .rejected
        cards[2].review = .accepted
        let session = VerifySession(list: cards, startingAt: cards[1].id)
        XCTAssertEqual(session.cards.map(\.title), ["B", "D"])
        XCTAssertEqual(session.count(nil), 2, "The skipped first card is still reported")
    }

    func testAListOfRejectedCardsShowsThem() throws {
        let cards = try makeCards(["A", "B"], in: makeContext())
        cards.forEach { $0.review = .rejected }
        XCTAssertEqual(VerifySession(list: cards).cards.map(\.title), ["A", "B"])
    }

    // MARK: - Deciding

    func testAcceptConfirmsAnUncertainPrinting() throws {
        let context = try makeContext()
        let cards = try makeCards(["A", "B"], in: context)
        cards[0].isPrintingUncertain = true
        let session = VerifySession(list: cards)
        XCTAssertTrue(session.decide(.accepted, in: context))
        XCTAssertEqual(cards[0].review, .accepted)
        XCTAssertFalse(cards[0].isPrintingUncertain)
        XCTAssertEqual(session.current?.title, "B")
    }

    func testRejectKeepsTheCardAndItsUncertainty() throws {
        let context = try makeContext()
        let cards = try makeCards(["A"], in: context)
        cards[0].isPrintingUncertain = true
        let session = VerifySession(list: cards)
        XCTAssertTrue(session.decide(.rejected, in: context))
        XCTAssertEqual(try context.fetch(FetchDescriptor<CollectionItem>()).map(\.review), [.rejected])
        XCTAssertTrue(cards[0].isPrintingUncertain)
        XCTAssertNil(session.current)
    }

    func testAFailedSaveStaysOnTheCard() throws {
        let context = try makeContext()
        let cards = try makeCards(["A"], in: context)
        cards[0].isPrintingUncertain = true
        let session = VerifySession(list: cards)
        XCTAssertFalse(session.decide(.accepted, in: context) { throw SaveFailure() })
        XCTAssertNil(cards[0].review)
        XCTAssertTrue(cards[0].isPrintingUncertain)
        XCTAssertEqual(session.current?.title, "A")
        XCTAssertNotNil(session.errorMessage)
    }

    func testGoingBackAllowsAnotherDecision() throws {
        let context = try makeContext()
        let cards = try makeCards(["A", "B"], in: context)
        let session = VerifySession(list: cards)
        XCTAssertFalse(session.canUndo)
        session.decide(.accepted, in: context)
        session.undoLastStep(in: context, undo: CardDeleteUndoStore())
        XCTAssertEqual(session.current?.title, "A")
        session.decide(.rejected, in: context)
        XCTAssertEqual(cards[0].review, .rejected)
    }

    func testUndoTakesBackADecisionAndSavesIt() throws {
        let context = try makeContext()
        let cards = try makeCards(["A", "B", "C"], in: context)
        cards[0].isPrintingUncertain = true
        cards[1].review = .rejected
        let undo = CardDeleteUndoStore()
        let session = VerifySession(list: cards, startingAt: cards[0].id)
        session.decide(.accepted, in: context)
        session.undoLastStep(in: context, undo: undo)
        XCTAssertNil(cards[0].review)
        XCTAssertTrue(cards[0].isPrintingUncertain)
        XCTAssertFalse(context.hasChanges, "Leaving now must not bring the decision back")
        XCTAssertFalse(session.canUndo)
        XCTAssertEqual(VerifySession(list: cards).cards.map(\.title), ["A", "C"], "A new pass shows the card again")
    }

    func testUndoRestoresWhatTheCardWasBefore() throws {
        let context = try makeContext()
        let cards = try makeCards(["A", "B"], in: context)
        cards[0].review = .rejected
        let session = VerifySession(list: cards, startingAt: cards[0].id)
        session.decide(.accepted, in: context)
        session.decide(.rejected, in: context)
        session.undoLastStep(in: context, undo: CardDeleteUndoStore())
        XCTAssertNil(cards[1].review)
        XCTAssertEqual(cards[0].review, .accepted, "Each undo takes back one decision")
        session.undoLastStep(in: context, undo: CardDeleteUndoStore())
        XCTAssertEqual(cards[0].review, .rejected)
    }

    func testAnUndoThatCannotBeSavedKeepsTheDecision() throws {
        let context = try makeContext()
        let cards = try makeCards(["A", "B"], in: context)
        cards[0].isPrintingUncertain = true
        let session = VerifySession(list: cards)
        session.decide(.accepted, in: context)
        session.undoLastStep(in: context, undo: CardDeleteUndoStore()) { throw SaveFailure() }
        XCTAssertEqual(cards[0].review, .accepted)
        XCTAssertFalse(cards[0].isPrintingUncertain)
        XCTAssertEqual(session.current?.title, "B")
        XCTAssertNotNil(session.errorMessage)
        XCTAssertTrue(session.canUndo)
    }

    func testStoppedPassResumesAndRejectedCardsGetTheirOwnPass() throws {
        let context = try makeContext()
        let cards = try makeCards(["A", "B", "C"], in: context)
        let first = VerifySession(list: cards)
        first.decide(.rejected, in: context)
        let resumed = VerifySession(list: cards)
        XCTAssertEqual(resumed.current?.title, "B")
        resumed.restart(with: .rejected)
        XCTAssertEqual(resumed.cards.map(\.title), ["A"])
    }

    func testDeletedCardsAreSkipped() throws {
        let context = try makeContext()
        let cards = try makeCards(["A", "B", "C"], in: context)
        let session = VerifySession(list: cards)
        context.delete(cards[1])
        try context.save()
        session.decide(.accepted, in: context)
        XCTAssertEqual(session.current?.title, "C")
        session.undoLastStep(in: context, undo: CardDeleteUndoStore())
        XCTAssertEqual(session.current?.title, "A")
    }

    // MARK: - Deleting

    func testDeletingShowsTheNextCardAndUndoBringsItBackInPlace() throws {
        let context = try makeContext()
        let undo = CardDeleteUndoStore()
        let cards = try makeCards(["A", "B", "C"], in: context)
        let id = cards[1].id
        let session = VerifySession(list: cards)
        session.decide(.accepted, in: context)
        session.deleteCurrent(in: context, undo: undo)
        try context.save()
        XCTAssertEqual(session.current?.title, "C")
        XCTAssertEqual(session.cards.count, 2)
        XCTAssertEqual(session.deletion?.title, "B")
        XCTAssertEqual(session.count(nil), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CollectionItem>()), 2)

        XCTAssertTrue(session.canUndo)
        session.undoLastStep(in: context, undo: undo)
        XCTAssertEqual(session.current?.id, id)
        XCTAssertEqual(session.cards.map(\.title), ["A", "B", "C"])
        XCTAssertNil(session.deletion)
        XCTAssertTrue(session.decide(.rejected, in: context))
        XCTAssertEqual(session.count(.rejected), 1)
    }

    func testDeletingTheLastCardEndsThePassAndCanBeUndone() throws {
        let context = try makeContext()
        let undo = CardDeleteUndoStore()
        let session = VerifySession(list: try makeCards(["A"], in: context))
        session.deleteCurrent(in: context, undo: undo)
        XCTAssertNil(session.current)
        XCTAssertTrue(session.canUndo)
        session.undoLastStep(in: context, undo: undo)
        XCTAssertEqual(session.current?.title, "A")
    }

    func testTheNextDecisionLeavesTheUndoToResults() throws {
        let context = try makeContext()
        let undo = CardDeleteUndoStore()
        let session = VerifySession(list: try makeCards(["A", "B"], in: context))
        session.deleteCurrent(in: context, undo: undo)
        session.decide(.accepted, in: context)
        XCTAssertNil(session.deletion)
        XCTAssertNotNil(undo.deletion(in: .results))
    }

    // MARK: - Layout

    func testPicturesFillTheSpaceAndKeepTheCardShape() {
        let folded = CGSize(width: 434, height: 528), unfolded = CGSize(width: 919, height: 519)
        XCTAssertFalse(VerifyCard.showsBoth(in: folded))
        XCTAssertTrue(VerifyCard.showsBoth(in: unfolded))
        XCTAssertEqual(VerifyCard.pictureSize(in: folded).height, 528)
        XCTAssertEqual(VerifyCard.pictureSize(in: unfolded).height, 519)
        let turned = VerifyCard.pictureSize(in: CGSize(width: 637, height: 801))
        XCTAssertEqual(turned.width, 306.5, accuracy: 0.01, "Two pictures share the width")
        XCTAssertEqual(turned.height, 306.5 * 88 / 63, accuracy: 0.01)
    }

    // MARK: - Swiping

    func testSwipeDirections() {
        XCTAssertEqual(VerifySwipe(toward: CGSize(width: 1, height: 0)), .accept)
        XCTAssertEqual(VerifySwipe(toward: CGSize(width: -1, height: 0)), .reject)
        XCTAssertEqual(VerifySwipe(toward: CGSize(width: 0, height: -1)), .delete)
        XCTAssertNil(VerifySwipe(toward: .zero))
    }

    func testASwipeKeepsItsAxisAndIgnoresDown() {
        let diagonal = CGSize(width: 90, height: -300)
        XCTAssertEqual(VerifySwipe.drag(for: diagonal, isHorizontal: true), CGSize(width: 90, height: 0))
        XCTAssertEqual(VerifySwipe.drag(for: diagonal, isHorizontal: false), CGSize(width: 0, height: -300))
        XCTAssertEqual(VerifySwipe.drag(for: CGSize(width: 0, height: 200), isHorizontal: false), .zero)
    }

    func testDeletingTakesALongerSwipeThanDeciding() {
        XCTAssertEqual(VerifySwipe.accept.progress(of: CGSize(width: 100, height: 0)), 1)
        XCTAssertLessThan(VerifySwipe.delete.progress(of: CGSize(width: 0, height: -100)), 1)
        XCTAssertEqual(VerifySwipe.delete.progress(of: CGSize(width: 0, height: -160)), 1)
    }

    // MARK: - Marks

    func testClearingMarksKeepsTheCardsAndTheirUncertainty() throws {
        let context = try makeContext()
        let cards = try makeCards(["A", "B", "C"], in: context)
        cards[0].review = .accepted
        cards[1].review = .rejected
        cards[1].isPrintingUncertain = true
        try VerificationMarks.clear(cards, save: context.save)
        XCTAssertEqual(cards.map(\.review), [nil, nil, nil])
        XCTAssertTrue(cards[1].isPrintingUncertain)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CollectionItem>()), 3)
    }

    func testMarksStayWhenClearingCannotBeSaved() throws {
        let cards = try makeCards(["A", "B"], in: makeContext())
        cards[0].review = .rejected
        XCTAssertThrowsError(try VerificationMarks.clear(cards) { throw CocoaError(.fileWriteUnknown) })
        XCTAssertEqual(cards.map(\.review), [.rejected, nil])
    }

    func testADecisionReplacesTheUncertainMark() throws {
        let card = try makeCards(["A"], in: makeContext())[0]
        XCTAssertNil(card.mark)
        card.isPrintingUncertain = true
        XCTAssertEqual(card.mark, .uncertain)
        card.review = .rejected
        XCTAssertEqual(card.mark, .rejected)
        card.review = .accepted
        XCTAssertEqual(card.mark, .accepted)
    }

    func testUncertainCardsSayWhatToCheck() throws {
        let card = try makeCards(["A"], in: makeContext())[0]
        XCTAssertNil(card.toRecognizedCard().uncertainty)
        card.isPrintingUncertain = true
        XCTAssertEqual(card.toRecognizedCard().uncertainty, "Printing uncertain")
        card.isNameUncertain = true
        XCTAssertEqual(card.toRecognizedCard().uncertainty, "Card uncertain")
        XCTAssertTrue(card.duplicate().isNameUncertain)
        XCTAssertTrue(CardItemSnapshot(card).makeItem().isNameUncertain)
        card.isPrintingUncertain = false
        XCTAssertNil(card.toRecognizedCard().uncertainty)
    }

    // MARK: - Elsewhere in the app

    func testCorrectingARejectedCardAcceptsIt() throws {
        let context = try makeContext()
        let card = try makeCards(["A"], in: context)[0]
        card.review = .rejected
        let draft = CardEditDraft(card: card.toRecognizedCard())
        draft.select(printing(), foil: false)
        XCTAssertTrue(draft.save(item: card, context: context, merge: false))
        XCTAssertEqual(card.review, .accepted)
    }

    func testAFailedCorrectionStaysRejected() throws {
        let context = try makeContext()
        let card = try makeCards(["A"], in: context)[0]
        card.review = .rejected
        let draft = CardEditDraft(card: card.toRecognizedCard()) { throw SaveFailure() }
        XCTAssertFalse(draft.save(item: card, context: context, merge: false))
        XCTAssertEqual(card.review, .rejected)
    }

    func testMovingACardToACollectionDropsTheDecision() throws {
        let context = try makeContext()
        let card = try makeCards(["A"], in: context)[0]
        card.review = .accepted
        let binder = CardCollection(name: "Binder")
        context.insert(binder)
        _ = try CardTransfer.perform(rows: [CardTransferRow(item: card)], operation: .move,
                                     destination: .collection(binder), context: context)
        XCTAssertNil(try XCTUnwrap(binder.items.first).review)
    }

    func testUndoingADeletionKeepsTheDecision() {
        let card = CollectionItem(title: "A", edition: "Set")
        card.review = .rejected
        XCTAssertEqual(CardItemSnapshot(card).makeItem().review, .rejected)
    }

    func testFilterFindsRejectedCards() throws {
        let cards = try makeCards(["A", "B", "C"], in: makeContext())
        cards[1].review = .rejected
        cards[2].review = .accepted
        let filter = CardFilterState()
        filter.review = .rejected
        XCTAssertTrue(filter.isFilterActive)
        XCTAssertEqual(filter.apply(to: cards).map(\.title), ["B"])
        filter.review = .notVerified
        XCTAssertEqual(filter.apply(to: cards).map(\.title), ["A"])
        filter.reset()
        XCTAssertEqual(filter.apply(to: cards).count, 3)
    }
}
