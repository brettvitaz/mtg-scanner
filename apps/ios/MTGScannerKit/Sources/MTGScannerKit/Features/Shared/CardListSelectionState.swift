import Foundation
import Observation

@MainActor
@Observable
final class CardListSelectionState {
    var isSelecting = false
    var selectedItems: Set<UUID> = []
    var transferRequest: CardTransferRequest?
    var sendRequest: CardKingdomSendRequest?

    func sendSelected(from items: [CollectionItem]) {
        let selected = items.filter { selectedItems.contains($0.id) }
        sendRequest = CardKingdomSendRequest(list: CardKingdomCardList(items: selected))
    }
}
