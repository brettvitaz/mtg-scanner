import Foundation
import SwiftData

@Model
public final class CollectionItem {
    public var id: UUID
    public var title: String
    public var edition: String
    public var setCode: String?
    public var collectorNumber: String?
    public var foil: Bool
    public var rarity: String?
    public var typeLine: String?
    public var oracleText: String?
    public var manaCost: String?
    public var power: String?
    public var toughness: String?
    public var loyalty: String?
    public var defense: String?
    public var scryfallId: String?
    public var imageUrl: String?
    public var setSymbolUrl: String?
    public var cardKingdomUrl: String?
    public var colorIdentity: String?
    public var priceRetail: String?
    public var priceBuy: String?
    public var qtyBuying: Int?
    public var addedAt: Date
    public var quantity: Int
    @Attribute(.externalStorage) public var resultScanJPEG: Data?
    public var originalRecognition: Data?
    /// True when local recognition could not settle the printing or the server reported a low confidence.
    /// Editing the card clears it.
    public var isPrintingUncertain: Bool = false
    /// Counts only while `isPrintingUncertain` is set: the card itself may be wrong, not just its printing.
    public var isNameUncertain: Bool = false
    /// Counts only while `isPrintingUncertain` is set: how often scans with evidence like this were right.
    public var printingConfidence: Double?
    /// True when a scan took the foil finish from its printing and saw no mark of it on the card.
    public var isFoilAssumed: Bool = false
    /// True when the person chose etched for a foil copy of a printing sold both ways. Never set for non-foil.
    public var isEtched: Bool = false
    /// Raw value of `review`. Only cards in Results have one.
    public var reviewStatus: String?

    @Relationship(inverse: \CardCollection.items)
    public var collection: CardCollection?

    @Relationship(inverse: \Deck.items)
    public var deck: Deck?

    public init(
        title: String,
        edition: String,
        setCode: String? = nil,
        collectorNumber: String? = nil,
        foil: Bool = false,
        rarity: String? = nil,
        typeLine: String? = nil,
        oracleText: String? = nil,
        manaCost: String? = nil,
        power: String? = nil,
        toughness: String? = nil,
        loyalty: String? = nil,
        defense: String? = nil,
        scryfallId: String? = nil,
        imageUrl: String? = nil,
        setSymbolUrl: String? = nil,
        cardKingdomUrl: String? = nil,
        colorIdentity: String? = nil,
        priceRetail: String? = nil,
        priceBuy: String? = nil,
        qtyBuying: Int? = nil,
        addedAt: Date = Date(),
        quantity: Int = 1,
        collection: CardCollection? = nil,
        deck: Deck? = nil
    ) {
        self.id = UUID()
        self.title = title
        self.edition = edition
        self.setCode = setCode
        self.collectorNumber = collectorNumber
        self.foil = foil
        self.rarity = rarity
        self.typeLine = typeLine
        self.oracleText = oracleText
        self.manaCost = manaCost
        self.power = power
        self.toughness = toughness
        self.loyalty = loyalty
        self.defense = defense
        self.scryfallId = scryfallId
        self.imageUrl = imageUrl
        self.setSymbolUrl = setSymbolUrl
        self.cardKingdomUrl = cardKingdomUrl
        self.colorIdentity = colorIdentity
        self.priceRetail = priceRetail
        self.priceBuy = priceBuy
        self.qtyBuying = qtyBuying
        self.addedAt = addedAt
        self.quantity = quantity
        self.collection = collection
        self.deck = deck
    }

    /// What to check, or nil for a sure match.
    var uncertainty: String? {
        guard isPrintingUncertain else { return nil }
        let problem = isNameUncertain ? "Card uncertain" : "Printing uncertain"
        guard let printingConfidence else { return problem }
        let percent = Int((printingConfidence * 100).rounded())
        return percent < 10 ? "\(problem), under 10% likely" : "\(problem), about \(percent)% likely"
    }

    /// The number in `uncertainty` for tight spaces. It is a rough estimate, hence the "~".
    var shortConfidence: String? {
        guard isPrintingUncertain, let printingConfidence else { return nil }
        let percent = Int((printingConfidence * 100).rounded())
        return percent < 10 ? "<10%" : "~\(percent)%"
    }

    /// The match confidence shown on the card's detail page.
    var matchConfidence: Double {
        isPrintingUncertain ? RecognizedCard.uncertainConfidence : 1.0
    }

    /// Convert to a RecognizedCard for use with CardDetailView.
    func toRecognizedCard() -> RecognizedCard {
        var card = RecognizedCard(
            id: id,
            title: title,
            edition: edition,
            collectorNumber: collectorNumber,
            foil: foil,
            confidence: matchConfidence,
            setCode: setCode,
            rarity: rarity,
            typeLine: typeLine,
            oracleText: oracleText,
            manaCost: manaCost,
            power: power,
            toughness: toughness,
            loyalty: loyalty,
            defense: defense,
            scryfallId: scryfallId,
            imageUrl: imageUrl,
            setSymbolUrl: setSymbolUrl,
            cardKingdomUrl: cardKingdomUrl,
            colorIdentity: colorIdentity
        )
        card.isNameUncertain = isNameUncertain
        card.isFoilAssumed = isFoilAssumed
        card.isEtched = isEtched
        card.printingConfidence = printingConfidence
        card.uncertainty = uncertainty
        return card
    }

    /// Returns true if this item represents the same card as another.
    /// Keyed by scryfallId when available; falls back to title, edition and number. The finish always counts.
    func matches(_ other: CollectionItem) -> Bool {
        if let a = scryfallId, let b = other.scryfallId, !a.isEmpty, !b.isEmpty {
            return a == b && finish == other.finish
        }
        return title == other.title
            && edition == other.edition
            && collectorNumber == other.collectorNumber
            && finish == other.finish
    }

    /// Returns true if this item represents the same printing as another, ignoring foil state.
    func matchesIgnoringFoil(_ other: CollectionItem) -> Bool {
        if let a = scryfallId, let b = other.scryfallId, !a.isEmpty, !b.isEmpty {
            return a == b
        }
        return title == other.title
            && edition == other.edition
            && collectorNumber == other.collectorNumber
    }

    /// Returns true when toggling foil would create a duplicate row among sibling items.
    func hasFoilCollision(in siblings: [CollectionItem]) -> Bool {
        let toggled = foil ? CardFinish.nonFoil : .foil
        return siblings.contains { sibling in
            sibling.id != id && sibling.finish == toggled && matchesIgnoringFoil(sibling)
        }
    }

    /// Toggles foil only when the target identity remains unique among sibling items.
    @discardableResult
    func toggleFoilIfNoDuplicate(in siblings: [CollectionItem]) -> Bool {
        guard !hasFoilCollision(in: siblings) else { return false }
        toggleFoilUnconditionally()
        return true
    }

    /// False when this printing is listed with only the finish that the card has.
    func canToggleFoil(among printings: [CardPrinting]) -> Bool {
        let printing = printings.first { $0.scryfallId != nil && $0.scryfallId == scryfallId }
        return CardPrinting.onlyFinishIsFoil(printing?.finishes) != foil
    }

    /// What was chosen for this copy. An only etched printing counts as foil here; see `foilTreatment`.
    var finish: CardFinish { foil ? (isEtched ? .etched : .foil) : .nonFoil }

    func setFinish(_ finish: CardFinish) {
        foil = finish != .nonFoil
        isEtched = finish == .etched
        isFoilAssumed = false
        clearPrices()
    }

    /// Toggles foil without any collision check.
    /// Used on the results page where users may legitimately hold both
    /// foil and non-foil copies of the same card in their inbox.
    func toggleFoilUnconditionally() {
        setFinish(foil ? .nonFoil : .foil)
    }

    /// Adds copies of the same card to this row. One confirmed copy confirms the row.
    func addCopies(_ count: Int, of other: CollectionItem) {
        quantity += count
        isFoilAssumed = isFoilAssumed && other.isFoilAssumed
        guard isPrintingUncertain && !other.isPrintingUncertain else { return }
        isPrintingUncertain = false
        isNameUncertain = other.isNameUncertain
        printingConfidence = other.printingConfidence
    }

    /// Create a copy of this item (for operations that need a standalone duplicate).
    func duplicate() -> CollectionItem {
        let copy = CollectionItem(
            title: title,
            edition: edition,
            setCode: setCode,
            collectorNumber: collectorNumber,
            foil: foil,
            rarity: rarity,
            typeLine: typeLine,
            oracleText: oracleText,
            manaCost: manaCost,
            power: power,
            toughness: toughness,
            loyalty: loyalty,
            defense: defense,
            scryfallId: scryfallId,
            imageUrl: imageUrl,
            setSymbolUrl: setSymbolUrl,
            cardKingdomUrl: cardKingdomUrl,
            colorIdentity: colorIdentity,
            priceRetail: priceRetail,
            priceBuy: priceBuy,
            qtyBuying: qtyBuying,
            quantity: quantity
        )
        copy.isPrintingUncertain = isPrintingUncertain
        copy.isNameUncertain = isNameUncertain
        copy.isFoilAssumed = isFoilAssumed
        copy.isEtched = isEtched
        copy.printingConfidence = printingConfidence
        return copy
    }
}

@Model
public final class CardCollection {
    public var id: UUID
    public var name: String
    @Relationship(deleteRule: .cascade)
    public var items: [CollectionItem]
    public var createdAt: Date
    public var updatedAt: Date

    public init(name: String) {
        self.id = UUID()
        self.name = name
        self.items = []
        self.createdAt = Date()
        self.updatedAt = Date()
    }
}

@Model
public final class Deck {
    public var id: UUID
    public var name: String
    @Relationship(deleteRule: .cascade)
    public var items: [CollectionItem]
    public var createdAt: Date
    public var updatedAt: Date

    public init(name: String) {
        self.id = UUID()
        self.name = name
        self.items = []
        self.createdAt = Date()
        self.updatedAt = Date()
    }
}

// MARK: - Convenience Initializers

extension CollectionItem {
    /// Create a CollectionItem from a recognized card, applying corrections if present.
    /// When a correction includes a `selectedPrintingSnapshot`, its fields take priority
    /// for image URL, Card Kingdom link, and other printing-specific metadata.
    convenience init(from card: RecognizedCard, correction: CardCorrection? = nil) {
        let printing = correction?.selectedPrintingSnapshot
        self.init(
            title: correction?.title.nonEmpty ?? card.title ?? "Unknown",
            edition: correction?.edition.nonEmpty ?? card.edition ?? "Unknown",
            setCode: printing?.setCode ?? card.setCode,
            collectorNumber: correction?.collectorNumber.nonEmpty ?? card.collectorNumber,
            foil: correction?.foil ?? card.foil ?? false,
            rarity: printing?.rarity ?? card.rarity,
            typeLine: printing?.typeLine ?? card.typeLine,
            oracleText: printing?.oracleText ?? card.oracleText,
            manaCost: printing?.manaCost ?? card.manaCost,
            power: printing?.power ?? card.power,
            toughness: printing?.toughness ?? card.toughness,
            loyalty: printing?.loyalty ?? card.loyalty,
            defense: printing?.defense ?? card.defense,
            scryfallId: printing?.scryfallId ?? card.scryfallId,
            imageUrl: printing?.imageUrl ?? card.imageUrl,
            setSymbolUrl: printing?.setSymbolUrl ?? card.setSymbolUrl,
            cardKingdomUrl: printing?.cardKingdomUrl ?? card.cardKingdomUrl,
            colorIdentity: printing?.colorIdentity ?? card.colorIdentity
        )
        isNameUncertain = card.isNameUncertain
        isFoilAssumed = card.isFoilAssumed && correction == nil
        isEtched = card.isEtched && correction == nil
        printingConfidence = card.printingConfidence
    }

    /// Create a CollectionItem from a specific card printing selected manually by the user.
    convenience init(from printing: CardPrinting, foil: Bool, quantity: Int) {
        self.init(
            title: printing.name,
            edition: printing.setName ?? printing.setCode,
            setCode: printing.setCode,
            collectorNumber: printing.collectorNumber,
            foil: foil,
            rarity: printing.rarity,
            typeLine: printing.typeLine,
            oracleText: printing.oracleText,
            manaCost: printing.manaCost,
            power: printing.power,
            toughness: printing.toughness,
            loyalty: printing.loyalty,
            defense: printing.defense,
            scryfallId: printing.scryfallId,
            imageUrl: printing.imageUrl,
            setSymbolUrl: printing.setSymbolUrl,
            cardKingdomUrl: foil ? (printing.cardKingdomFoilUrl ?? printing.cardKingdomUrl) : printing.cardKingdomUrl,
            colorIdentity: printing.colorIdentity,
            quantity: quantity
        )
    }
}

// MARK: - Array Helpers

extension Array where Element == CollectionItem {
    /// Sum of quantities across all items. Treats a stored quantity of 0 as 1 for migration safety.
    var totalQuantity: Int {
        reduce(0) { $0 + Swift.max(1, $1.quantity) }
    }
}

/// Merge `item` into `existingItems` if a matching card is found, otherwise insert as a new row.
///
/// The `assign` closure is called on the item only when it is newly inserted (no match found).
/// Use it to set the collection/deck relationship so it is never set before the duplicate check,
/// which would cause SwiftData to auto-track the item as a duplicate.
/// Returns the item that was updated or inserted.
@discardableResult
func mergeOrInsert(
    _ item: CollectionItem,
    into existingItems: [CollectionItem],
    context: ModelContext,
    assign: (CollectionItem) -> Void = { _ in }
) -> CollectionItem {
    if let existing = existingItems.first(where: { $0.matches(item) }) {
        existing.addCopies(item.quantity, of: item)
        return existing
    }
    assign(item)
    context.insert(item)
    return item
}
