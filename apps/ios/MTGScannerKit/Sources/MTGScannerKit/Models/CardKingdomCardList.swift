import Foundation

/// Line formats accepted by Card Kingdom's builder.
enum CardKingdomListFormat: String, CaseIterable, Identifiable {
    /// "4 Plains [M20] 261 *F*". A card with no known set or an uncertain printing goes by name only.
    case exactPrinting
    /// "4 Ancient Den". Carries no printing or finish.
    case cardName

    /// Where the send page remembers the last choice.
    static let preferenceKey = "cardKingdomListFormat"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cardName: return "Card name"
        case .exactPrinting: return "Exact printing"
        }
    }

    var guidance: String {
        switch self {
        case .exactPrinting:
            return "Set, collector number and foil are sent. If a finish isn’t available, Card Kingdom may use "
                + "another one, so check each card there before you sell or buy."
        case .cardName:
            return "Only names and quantities are sent. Card Kingdom may pick a different printing or a "
                + "non-foil, so check the set and finish of every card there before you sell or buy."
        }
    }

    func description(of item: CollectionItem) -> String {
        let name = item.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard self == .exactPrinting, let set = item.knownSetCode else { return name }
        var parts = [name, "[\(set)]"]
        if let number = item.collectorNumber?.trimmingCharacters(in: .whitespaces), !number.isEmpty {
            parts.append(number)
        }
        if item.foil { parts.append(item.foilTreatment == .etched ? "*E*" : "*F*") }
        return parts.joined(separator: " ")
    }
}

private extension CollectionItem {
    var knownSetCode: String? {
        guard !isPrintingUncertain, let set = setCode?.trimmingCharacters(in: .whitespaces),
              !set.isEmpty else { return nil }
        return set.uppercased()
    }
}

/// The selected cards, as sent to Card Kingdom's builder and summarized for review.
/// Keeps values, not items: the page stays open while other tabs can delete saved cards.
struct CardKingdomCardList {
    /// Leaves out cards CK is not buying. Cards with an unknown status still count.
    let buylist: CardPriceTotal
    let retail: CardPriceTotal
    let totalQuantity: Int
    let notBuyingQuantity: Int
    let unknownBuyingQuantity: Int
    /// Copies the exact format can only send by name.
    let unknownPrintingQuantity: Int
    private let linesByFormat: [CardKingdomListFormat: [String]]

    init(items: [CollectionItem]) {
        buylist = CardPriceTotal(items: items.filter { $0.qtyBuying != 0 }, price: \.priceBuy)
        retail = CardPriceTotal(items: items, price: \.priceRetail)
        totalQuantity = items.totalQuantity
        notBuyingQuantity = items.filter { $0.qtyBuying == 0 }.totalQuantity
        unknownBuyingQuantity = items.filter { ($0.qtyBuying ?? -1) < 0 }.totalQuantity
        unknownPrintingQuantity = items.filter { $0.knownSetCode == nil }.totalQuantity
        linesByFormat = Dictionary(uniqueKeysWithValues: CardKingdomListFormat.allCases.map {
            ($0, Self.lines(for: items, format: $0))
        })
    }

    func lines(format: CardKingdomListFormat) -> [String] { linesByFormat[format, default: []] }

    func text(format: CardKingdomListFormat) -> String {
        lines(format: format).joined(separator: "\n")
    }

    /// One line per distinct card, by name, with quantities combined.
    private static func lines(for items: [CollectionItem], format: CardKingdomListFormat) -> [String] {
        var quantities: [String: Int] = [:]
        for item in items {
            quantities[format.description(of: item), default: 0] += max(1, item.quantity)
        }
        return quantities
            .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { "\($0.value) \($0.key)" }
    }
}
