import Foundation
import Observation

/// Cards picked in a list. A picked card that a search or filter hides stays picked and counts again once
/// it is shown, but while hidden it is left out of the count and of every action.
@MainActor
@Observable
final class CardListSelectionState {
    var isSelecting = false
    var selectedItems: Set<UUID> = []
    var transferRequest: CardTransferRequest?
    var sendRequest: CardKingdomSendRequest?

    func start() {
        selectedItems = []
        isSelecting = true
    }

    func finish() {
        isSelecting = false
        selectedItems = []
    }

    /// The picked cards among those shown, in the order shown.
    func selected(in shown: @autoclosure () -> [CollectionItem]) -> [CollectionItem] {
        guard isSelecting, !selectedItems.isEmpty else { return [] }
        return shown().filter { selectedItems.contains($0.id) }
    }

    func hasSelectedAll(of shown: [CollectionItem]) -> Bool {
        !shown.isEmpty && shown.allSatisfy { selectedItems.contains($0.id) }
    }

    /// Adds or removes the cards shown. Cards picked under another search keep their state.
    func toggleAll(of shown: [CollectionItem]) {
        let ids = shown.map(\.id)
        if hasSelectedAll(of: shown) {
            selectedItems.subtract(ids)
        } else {
            selectedItems.formUnion(ids)
        }
    }

    /// The list's name, or in select mode how many cards are picked.
    func navigationTitle(_ name: String, for shown: @autoclosure () -> [CollectionItem]) -> String {
        guard isSelecting else { return name }
        let count = selected(in: shown()).count
        return count == 0 ? "Select Cards" : "\(count) Selected"
    }

    func transferSelected(from shown: [CollectionItem], operation: CardTransferOperation) {
        transferRequest = CardTransferRequest(items: selected(in: shown), operation: operation, isBulk: true)
    }

    func sendSelected(from shown: [CollectionItem]) {
        sendRequest = CardKingdomSendRequest(list: CardKingdomCardList(items: selected(in: shown)))
    }
}
