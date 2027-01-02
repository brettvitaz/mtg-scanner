import Foundation

struct CardItemSnapshot: Equatable, Identifiable {
    var id: UUID
    private(set) var card: RecognizedCard
    let priceRetail: String?
    let priceBuy: String?
    let qtyBuying: Int?
    let addedAt: Date
    var quantity: Int
    let resultScanJPEG: Data?
    let originalRecognition: Data?
    var isPrintingUncertain: Bool
    let review: ScanReview?

    init(_ item: CollectionItem) {
        id = item.id
        card = item.toRecognizedCard()
        priceRetail = item.priceRetail
        priceBuy = item.priceBuy
        qtyBuying = item.qtyBuying
        addedAt = item.addedAt
        quantity = item.quantity
        resultScanJPEG = item.resultScanJPEG
        originalRecognition = item.originalRecognition
        isPrintingUncertain = item.isPrintingUncertain
        review = item.review
    }

    func matches(_ other: Self) -> Bool {
        guard card.foil == other.card.foil, card.isEtched == other.card.isEtched else { return false }
        if let lhs = card.scryfallId?.nonEmpty, let rhs = other.card.scryfallId?.nonEmpty {
            return lhs == rhs
        }
        return card.title == other.card.title && card.edition == other.card.edition
            && card.collectorNumber == other.card.collectorNumber
    }

    /// One confirmed copy confirms the row it joins.
    mutating func confirm(ifSureIn other: Self) {
        card.isFoilAssumed = card.isFoilAssumed && other.card.isFoilAssumed
        guard isPrintingUncertain && !other.isPrintingUncertain else { return }
        isPrintingUncertain = false
        card.isNameUncertain = other.card.isNameUncertain
        card.printingConfidence = other.card.printingConfidence
    }

    func hasSameInventory(as other: Self) -> Bool {
        id == other.id && quantity == other.quantity && card.foil == other.card.foil
            && card.scryfallId == other.card.scryfallId && card.title == other.card.title
            && card.edition == other.card.edition && card.setCode == other.card.setCode
            && card.collectorNumber == other.card.collectorNumber
            && isPrintingUncertain == other.isPrintingUncertain && card.isEtched == other.card.isEtched
    }

    private var printingMetadata: [String?] {
        [card.title, card.edition, card.setCode, card.collectorNumber, card.scryfallId,
         card.rarity, card.typeLine, card.oracleText, card.manaCost, card.power, card.toughness,
         card.loyalty, card.defense, card.imageUrl, card.setSymbolUrl, card.cardKingdomUrl, card.colorIdentity]
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.quantity == rhs.quantity && lhs.addedAt == rhs.addedAt
            && lhs.card.foil == rhs.card.foil && lhs.printingMetadata == rhs.printingMetadata
            && lhs.resultScanJPEG == rhs.resultScanJPEG && lhs.originalRecognition == rhs.originalRecognition
            && lhs.isPrintingUncertain == rhs.isPrintingUncertain && lhs.review == rhs.review
            && lhs.card.isEtched == rhs.card.isEtched && lhs.priceRetail == rhs.priceRetail
            && lhs.priceBuy == rhs.priceBuy && lhs.qtyBuying == rhs.qtyBuying
    }

    func restoreValues(on item: CollectionItem) {
        item.apply(printing: CardPrinting(card: card), foil: card.foil ?? false)
        item.setCode = card.setCode
        item.priceRetail = priceRetail
        item.priceBuy = priceBuy
        item.qtyBuying = qtyBuying
        item.addedAt = addedAt
        item.quantity = quantity
        item.resultScanJPEG = resultScanJPEG
        item.originalRecognition = originalRecognition
        item.isPrintingUncertain = isPrintingUncertain
        item.isNameUncertain = card.isNameUncertain
        item.isFoilAssumed = card.isFoilAssumed
        item.isEtched = card.isEtched
        item.printingConfidence = card.printingConfidence
        item.review = review
    }

    func makeItem() -> CollectionItem {
        let item = CollectionItem(from: card)
        item.id = id
        restoreValues(on: item)
        return item
    }
}

struct CardListSnapshot: Equatable {
    let id: UUID
    let kind: CardListKind
    let name: String
    let createdAt: Date
    var updatedAt: Date
    var items: [CardItemSnapshot]

    func hasSameInventory(as other: Self) -> Bool {
        id == other.id && kind == other.kind && name == other.name && items.count == other.items.count
            && zip(items, other.items).allSatisfy { $0.hasSameInventory(as: $1) }
    }
}

enum CardListKind: String {
    case collection = "Collection"
    case deck = "Deck"
}
