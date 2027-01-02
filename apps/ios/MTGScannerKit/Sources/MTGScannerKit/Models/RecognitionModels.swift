import Foundation

struct RecognizedCard: Identifiable, Sendable {
    /// Shown for every card marked uncertain. Local results that did not settle the printing were right
    /// about this often on 600 saved scans.
    static let uncertainConfidence = 0.7

    /// The cutoff shared by the saved uncertain mark and the low-confidence filter.
    static func isLowConfidence(_ confidence: Double) -> Bool { confidence < 0.85 }

    let id: UUID
    let title: String?
    let edition: String?
    let collectorNumber: String?
    let foil: Bool?
    let confidence: Double
    let notes: String?
    let setCode: String?
    let rarity: String?
    let typeLine: String?
    let oracleText: String?
    let manaCost: String?
    let power: String?
    let toughness: String?
    let loyalty: String?
    let defense: String?
    let scryfallId: String?
    let imageUrl: String?
    let setSymbolUrl: String?
    let cardKingdomUrl: String?
    let cardKingdomFoilUrl: String?
    let colorIdentity: String?
    /// If the match is uncertain, the card itself may be wrong, not just its printing.
    var isNameUncertain = false
    /// True when the card is foil only because its printing comes in no other finish.
    var isFoilAssumed = false
    /// True when the person chose etched for a saved foil copy; see `CollectionItem.isEtched`.
    var isEtched = false
    var finish: CardFinish { CardFinish(isFoil: foil ?? false, isEtched: isEtched) }
    /// How often scans with evidence like this had the right printing. Nil when it was not measured.
    var printingConfidence: Double?
    /// What to check on a saved card, or nil for a sure match.
    var uncertainty: String?

    init(
        id: UUID = UUID(),
        title: String? = nil,
        edition: String? = nil,
        collectorNumber: String? = nil,
        foil: Bool? = nil,
        confidence: Double = 0,
        notes: String? = nil,
        setCode: String? = nil,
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
        cardKingdomFoilUrl: String? = nil,
        colorIdentity: String? = nil
    ) {
        self.id = id
        self.title = title
        self.edition = edition
        self.collectorNumber = collectorNumber
        self.foil = foil
        self.confidence = confidence
        self.notes = notes
        self.setCode = setCode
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
        self.cardKingdomFoilUrl = cardKingdomFoilUrl
        self.colorIdentity = colorIdentity
    }
}

/// Mutable correction overlay for a recognized card.
struct CardCorrection: Identifiable, Codable {
    let id: UUID           // matches RecognizedCard.id
    var title: String
    var edition: String
    var collectorNumber: String
    var foil: Bool
    var selectedPrintingSnapshot: CardPrinting?

    init(from card: RecognizedCard) {
        self.id = card.id
        self.title = card.title ?? ""
        self.edition = card.edition ?? ""
        self.collectorNumber = card.collectorNumber ?? ""
        self.foil = card.foil ?? false
        self.selectedPrintingSnapshot = nil
    }
}

/// A printing of a card.
struct CardPrinting: Codable, Identifiable, Equatable, Hashable, Sendable {
    var id: String { "\(setCode)-\(collectorNumber ?? "unknown")" }
    let name: String
    let setCode: String
    let setName: String?
    let collectorNumber: String?
    let rarity: String?
    let typeLine: String?
    let oracleText: String?
    let manaCost: String?
    let power: String?
    let toughness: String?
    let loyalty: String?
    let defense: String?
    let scryfallId: String?
    let imageUrl: String?
    let setSymbolUrl: String?
    let cardKingdomUrl: String?
    let cardKingdomFoilUrl: String?
    let colorIdentity: String?
    var finishes: String?

    enum CodingKeys: String, CodingKey {
        case name
        case setCode = "set_code"
        case setName = "set_name"
        case collectorNumber = "collector_number"
        case rarity
        case typeLine = "type_line"
        case oracleText = "oracle_text"
        case manaCost = "mana_cost"
        case power
        case toughness
        case loyalty
        case defense
        case scryfallId = "scryfall_id"
        case imageUrl = "image_url"
        case setSymbolUrl = "set_symbol_url"
        case cardKingdomUrl = "card_kingdom_url"
        case cardKingdomFoilUrl = "card_kingdom_foil_url"
        case colorIdentity = "color_identity"
        case finishes
    }

    /// True if this printing is available in foil, etched included. Defaults to true when finishes data is absent.
    var hasFoil: Bool { finishes.map { $0.split(separator: ",").contains { $0 != "nonfoil" } } ?? true }
    /// True if this printing is available in non-foil. Defaults to true when finishes data is absent.
    var hasNonFoil: Bool { finishes.map { $0.split(separator: ",").contains("nonfoil") } ?? true }
    /// True if this printing is available only in foil (no non-foil option).
    var isFoilOnly: Bool { hasFoil && !hasNonFoil }
    /// True if this printing is available only in non-foil (no foil option).
    var isNonFoilOnly: Bool { hasNonFoil && !hasFoil }

    /// Whether the only finish is foil. Nil when both finishes exist or the finishes are unknown.
    static func onlyFinishIsFoil(_ finishes: String?) -> Bool? {
        guard let all = finishes?.split(separator: ","), !all.isEmpty else { return nil }
        let nonFoil = all.filter { $0 == "nonfoil" }.count
        return nonFoil == 0 ? true : nonFoil == all.count ? false : nil
    }
}

/// Data model for a card identification toast notification.
struct IdentifiedCard: Identifiable {
    let id: UUID
    let title: String
    let isFoil: Bool
    let setCode: String
    let collectorNumber: String
    let createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        isFoil: Bool,
        setCode: String,
        collectorNumber: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.isFoil = isFoil
        self.setCode = setCode
        self.collectorNumber = collectorNumber
        self.createdAt = createdAt
    }

    /// Creates an IdentifiedCard from a RecognizedCard
    init(from card: RecognizedCard) {
        self.id = card.id
        self.title = card.title ?? "Unknown Card"
        self.isFoil = card.foil ?? false
        self.setCode = card.setCode ?? ""
        self.collectorNumber = card.collectorNumber ?? ""
        self.createdAt = Date()
    }
}

/// Card Kingdom's prices for one printing and finish.
struct CardPrice: Equatable {
    static let unlisted = CardPrice(priceRetail: nil, qtyRetail: nil, priceBuy: nil, qtyBuying: nil, url: nil)

    let priceRetail: String?
    let qtyRetail: Int?
    let priceBuy: String?
    let qtyBuying: Int?
    let url: String?
}
