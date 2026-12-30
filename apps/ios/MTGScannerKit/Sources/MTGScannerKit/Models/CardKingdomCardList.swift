import Foundation

/// Line formats accepted by Card Kingdom's builder.
enum CardKingdomListFormat: String, CaseIterable, Identifiable {
    /// "4 Plains [M20] 261 *F*". A card with no known set goes by name only.
    case exactPrinting
    /// "4 Ancient Den". Carries no printing or finish.
    case cardName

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
        if item.foil { parts.append("*F*") }
        return parts.joined(separator: " ")
    }
}

private extension CollectionItem {
    var knownSetCode: String? {
        guard let set = setCode?.trimmingCharacters(in: .whitespaces), !set.isEmpty else { return nil }
        return set.uppercased()
    }
}

/// The selected cards, as sent to Card Kingdom's builder and summarized for review.
struct CardKingdomCardList {
    let items: [CollectionItem]

    var pricing: CardListPricing { CardListPricing(items: items) }
    var notBuyingQuantity: Int { items.filter { $0.qtyBuying == 0 }.totalQuantity }
    var unknownBuyingQuantity: Int { items.filter { ($0.qtyBuying ?? -1) < 0 }.totalQuantity }

    /// Copies the exact format can only send by name.
    var unknownPrintingQuantity: Int { items.filter { $0.knownSetCode == nil }.totalQuantity }

    /// One line per distinct card in the chosen format, by name, with quantities combined.
    func lines(format: CardKingdomListFormat) -> [String] {
        var quantities: [String: Int] = [:]
        for item in items {
            quantities[format.description(of: item), default: 0] += max(1, item.quantity)
        }
        return quantities
            .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { "\($0.value) \($0.key)" }
    }

    func text(format: CardKingdomListFormat) -> String {
        lines(format: format).joined(separator: "\n")
    }
}
