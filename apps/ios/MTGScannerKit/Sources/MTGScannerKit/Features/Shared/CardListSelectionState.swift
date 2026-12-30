import Foundation
import Observation

@MainActor
@Observable
final class CardListSelectionState {
    var isSelecting = false
    var selectedItems: Set<UUID> = []
    var transferRequest: CardTransferRequest?
    var sellRequest: CardKingdomSellRequest?

    func sellSelected(from items: [CollectionItem]) {
        sellRequest = CardKingdomSellRequest(items: items.filter { selectedItems.contains($0.id) })
    }
}
