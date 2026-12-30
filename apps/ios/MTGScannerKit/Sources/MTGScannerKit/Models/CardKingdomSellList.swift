import Foundation

/// Line formats accepted by Card Kingdom's builder.
enum CardKingdomListFormat: String, CaseIterable, Identifiable {
    /// "4 Ancient Den". Works for everyone, but carries no printing or finish.
    case cardName
    /// "4 Plains [M20] 261 *F*". Card Kingdom currently reads this only for signed-in customers.
    case exactPrinting

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cardName: return "Card name"
        case .exactPrinting: return "Exact printing"
        }
    }

    var guidance: String {
        switch self {
        case .cardName:
            return "Only names and quantities are sent. Card Kingdom may pick a different printing or a "
                + "non-foil, so check the set and finish of every card there before you submit."
        case .exactPrinting:
            return "Sends set, collector number and foil. You need to be signed in to Card Kingdom for this "
                + "to work. If a finish is unavailable, Card Kingdom may use another one, so still check each card."
        }
    }

    func description(of item: CollectionItem) -> String {
        let name = item.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard self == .exactPrinting else { return name }
        var parts = [name]
        if let set = item.setCode?.trimmingCharacters(in: .whitespaces), !set.isEmpty {
            parts.append("[\(set.uppercased())]")
            // A collector number means nothing without its set.
            if let number = item.collectorNumber?.trimmingCharacters(in: .whitespaces), !number.isEmpty {
                parts.append(number)
            }
        }
        if item.foil { parts.append("*F*") }
        return parts.joined(separator: " ")
    }
}

/// The selected cards, as handed to Card Kingdom's builder and summarized for review.
struct CardKingdomSellList {
    let items: [CollectionItem]

    var pricing: CardListPricing { CardListPricing(items: items) }
    var notBuyingQuantity: Int { items.filter { $0.qtyBuying == 0 }.totalQuantity }
    var unknownBuyingQuantity: Int { items.filter { ($0.qtyBuying ?? -1) < 0 }.totalQuantity }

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
