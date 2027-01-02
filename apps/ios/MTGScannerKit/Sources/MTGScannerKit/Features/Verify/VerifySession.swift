import Foundation
import SwiftData

/// One pass through scanned cards. Decisions are saved on the cards, so a stopped pass can be resumed.
@MainActor
@Observable
final class VerifySession: Identifiable, Hashable {
    /// The card deleted last, until the next decision.
    struct Deletion {
        let title: String
        fileprivate let cardID: UUID
        fileprivate let undoID: UUID
        fileprivate let listIndex: Int
        fileprivate let cardIndex: Int
    }

    /// A decision made in this pass and what the card was before it.
    private struct Decision {
        let card: CollectionItem
        let review: ScanReview?
        let isPrintingUncertain: Bool
    }

    private var list: [CollectionItem]
    private(set) var cards: [CollectionItem]
    private(set) var position = 0
    private(set) var deletion: Deletion?
    private var decisions: [Decision] = []
    var errorMessage: String?

    /// Keeps the order of `list`. Cards decided earlier are skipped, except the one to start at.
    /// A list without undecided cards, such as one filtered to rejected cards, shows the rejected ones.
    init(list: [CollectionItem], startingAt start: UUID? = nil) {
        self.list = list
        let first = start.flatMap { id in list.firstIndex { $0.id == id } } ?? 0
        let wanted: ScanReview? = list.contains { $0.review == nil } ? nil : .rejected
        cards = list[first...].filter { $0.review == wanted || $0.id == start }
    }

    var current: CollectionItem? {
        guard cards.indices.contains(position), cards[position].isAvailable else { return nil }
        return cards[position]
    }

    var upcoming: [CollectionItem] { cards.dropFirst(position + 1).prefix(3).filter(\.isAvailable) }

    var canUndo: Bool { deletion != nil || decisions.contains { $0.card.isAvailable } }

    func count(_ review: ScanReview?) -> Int { list.filter { $0.isAvailable && $0.review == review }.count }

    /// Rejecting only marks the card for follow-up.
    @discardableResult
    func decide(_ review: ScanReview, in context: ModelContext, save: (() throws -> Void)? = nil) -> Bool {
        guard let card = current else { return false }
        let previous = Decision(card: card, review: card.review, isPrintingUncertain: card.isPrintingUncertain)
        card.review = review
        if review == .accepted { card.isPrintingUncertain = false }
        do {
            try (save ?? context.save)()
        } catch {
            card.review = previous.review
            card.isPrintingUncertain = previous.isPrintingUncertain
            errorMessage = "Your decision could not be saved. Please try again."
            return false
        }
        decisions.append(previous)
        deletion = nil
        position += 1
        skipMissingCards()
        return true
    }

    /// Takes the current card out of Results and shows the next one.
    func deleteCurrent(in context: ModelContext, undo: CardDeleteUndoStore) {
        guard let card = current, let listIndex = list.firstIndex(where: { $0.id == card.id }) else { return }
        undo.register([card], in: .results)
        deletion = undo.deletion(in: .results).map {
            Deletion(title: card.title, cardID: card.id, undoID: $0.id, listIndex: listIndex, cardIndex: position)
        }
        list.remove(at: listIndex)
        cards.remove(at: position)
        skipMissingCards()
        context.delete(card)
    }

    /// Puts the card deleted last back where it was and shows it.
    private func undoDelete(in context: ModelContext, undo: CardDeleteUndoStore) {
        guard let deletion else { return }
        let id = deletion.cardID
        do {
            try undo.restore(in: .results, deletionID: deletion.undoID, context: context, commit: context.save)
            let query = FetchDescriptor<CollectionItem>(predicate: #Predicate { $0.id == id })
            // Restoring makes a new object for the card.
            guard let card = try context.fetch(query).first else { return }
            list.insert(card, at: deletion.listIndex)
            cards.insert(card, at: deletion.cardIndex)
            position = deletion.cardIndex
            self.deletion = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Brings back a card that was just deleted, or else takes back the last decision and shows its card.
    func undoLastStep(in context: ModelContext, undo: CardDeleteUndoStore, save: (() throws -> Void)? = nil) {
        if deletion == nil {
            undoDecision(save: save ?? context.save)
        } else {
            undoDelete(in: context, undo: undo)
        }
    }

    /// Saved at once, so leaving right after doesn't keep the decision.
    private func undoDecision(save: () throws -> Void) {
        guard let last = decisions.lastIndex(where: { $0.card.isAvailable }) else { return }
        let decision = decisions[last]
        let card = decision.card
        guard let index = cards.firstIndex(where: { $0 === card }) else { return }
        let decided = (review: card.review, isPrintingUncertain: card.isPrintingUncertain)
        card.review = decision.review
        card.isPrintingUncertain = decision.isPrintingUncertain
        do {
            try save()
        } catch {
            card.review = decided.review
            card.isPrintingUncertain = decided.isPrintingUncertain
            errorMessage = "The last step could not be undone. Please try again."
            return
        }
        decisions.removeSubrange(last...)
        position = index
    }

    /// Starts another pass through the same list.
    func restart(with review: ScanReview?) {
        cards = list.filter { $0.isAvailable && $0.review == review }
        position = 0
        deletion = nil
        decisions = []
    }

    /// Moves past cards that were deleted, or moved out of Results from their details.
    func skipMissingCards() {
        while cards.indices.contains(position), !cards[position].isAvailable { position += 1 }
    }

    nonisolated static func == (lhs: VerifySession, rhs: VerifySession) -> Bool { lhs === rhs }

    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

private extension CollectionItem {
    /// Whether the card is still in Results. A deleted card's values can no longer be read.
    var isAvailable: Bool { !isDeleted && modelContext != nil && collection == nil && deck == nil }
}
