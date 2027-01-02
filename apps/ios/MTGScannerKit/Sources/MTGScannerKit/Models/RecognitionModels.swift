import Foundation

struct RecognitionResult: Codable {
    let cards: [RecognizedCard]

    static let sample = RecognitionResult(cards: [
        RecognizedCard(
            title: "Lightning Bolt",
            edition: "Magic 2010",
            collectorNumber: "146",
            foil: false,
            confidence: 0.98,
            notes: "Mocked recognition result for upload 'lightning-bolt.jpg' (image/jpeg).",
            setCode: "M10",
            rarity: "common",
            typeLine: "Instant",
            oracleText: "Lightning Bolt deals 3 damage to any target.",
            manaCost: "{R}",
            imageUrl: "https://api.scryfall.com/cards/e3285e6b-3e79-4d7c-bf96-d920f973b122?format=image&version=normal",
            setSymbolUrl: "https://svgs.scryfall.io/sets/m10.svg"
        )
    ])
}

struct RecognizedCard: Codable, Identifiable, Sendable {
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
    let cropImageData: String?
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
        colorIdentity: String? = nil,
        cropImageData: String? = nil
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
        self.cropImageData = cropImageData
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // The server gives a confidence, but not what it is unsure of.
        self.isNameUncertain = true
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.title = try container.decodeIfPresent(String.self, forKey: .title)
        self.edition = try container.decodeIfPresent(String.self, forKey: .edition)
        self.collectorNumber = try container.decodeIfPresent(String.self, forKey: .collectorNumber)
        self.foil = try container.decodeIfPresent(Bool.self, forKey: .foil)
        self.confidence = try container.decode(Double.self, forKey: .confidence)
        self.notes = try container.decodeIfPresent(String.self, forKey: .notes)
        self.setCode = try container.decodeIfPresent(String.self, forKey: .setCode)
        self.rarity = try container.decodeIfPresent(String.self, forKey: .rarity)
        self.typeLine = try container.decodeIfPresent(String.self, forKey: .typeLine)
        self.oracleText = try container.decodeIfPresent(String.self, forKey: .oracleText)
        self.manaCost = try container.decodeIfPresent(String.self, forKey: .manaCost)
        self.power = try container.decodeIfPresent(String.self, forKey: .power)
        self.toughness = try container.decodeIfPresent(String.self, forKey: .toughness)
        self.loyalty = try container.decodeIfPresent(String.self, forKey: .loyalty)
        self.defense = try container.decodeIfPresent(String.self, forKey: .defense)
        self.scryfallId = try container.decodeIfPresent(String.self, forKey: .scryfallId)
        self.imageUrl = try container.decodeIfPresent(String.self, forKey: .imageUrl)
        self.setSymbolUrl = try container.decodeIfPresent(String.self, forKey: .setSymbolUrl)
        self.cardKingdomUrl = try container.decodeIfPresent(String.self, forKey: .cardKingdomUrl)
        self.cardKingdomFoilUrl = try container.decodeIfPresent(String.self, forKey: .cardKingdomFoilUrl)
        self.colorIdentity = try container.decodeIfPresent(String.self, forKey: .colorIdentity)
        self.cropImageData = try container.decodeIfPresent(String.self, forKey: .cropImageData)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(edition, forKey: .edition)
        try container.encodeIfPresent(collectorNumber, forKey: .collectorNumber)
        try container.encodeIfPresent(foil, forKey: .foil)
        try container.encode(confidence, forKey: .confidence)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encodeIfPresent(setCode, forKey: .setCode)
        try container.encodeIfPresent(rarity, forKey: .rarity)
        try container.encodeIfPresent(typeLine, forKey: .typeLine)
        try container.encodeIfPresent(oracleText, forKey: .oracleText)
        try container.encodeIfPresent(manaCost, forKey: .manaCost)
        try container.encodeIfPresent(power, forKey: .power)
        try container.encodeIfPresent(toughness, forKey: .toughness)
        try container.encodeIfPresent(loyalty, forKey: .loyalty)
        try container.encodeIfPresent(defense, forKey: .defense)
        try container.encodeIfPresent(scryfallId, forKey: .scryfallId)
        try container.encodeIfPresent(imageUrl, forKey: .imageUrl)
        try container.encodeIfPresent(setSymbolUrl, forKey: .setSymbolUrl)
        try container.encodeIfPresent(cardKingdomUrl, forKey: .cardKingdomUrl)
        try container.encodeIfPresent(cardKingdomFoilUrl, forKey: .cardKingdomFoilUrl)
        try container.encodeIfPresent(colorIdentity, forKey: .colorIdentity)
        try container.encodeIfPresent(cropImageData, forKey: .cropImageData)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case edition
        case collectorNumber = "collector_number"
        case foil
        case confidence
        case notes
        case setCode = "set_code"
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
        case cropImageData = "crop_image_data"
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

/// A printing of a card from the printings endpoint.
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

/// Response from the printings endpoint.
struct CardPrintingsResponse: Codable {
    let printings: [CardPrinting]
}

/// Response from the card name search endpoint.
struct CardSearchResponse: Codable {
    let names: [String]
}

/// Card Kingdom price data from the price endpoint.
struct CardPrice: Codable, Equatable {
    static let unlisted = CardPrice(priceRetail: nil, qtyRetail: nil, priceBuy: nil, qtyBuying: nil, url: nil)

    let priceRetail: String?
    let qtyRetail: Int?
    let priceBuy: String?
    let qtyBuying: Int?
    let url: String?

    enum CodingKeys: String, CodingKey {
        case priceRetail = "price_retail"
        case qtyRetail = "qty_retail"
        case priceBuy = "price_buy"
        case qtyBuying = "qty_buying"
        case url
    }
}
