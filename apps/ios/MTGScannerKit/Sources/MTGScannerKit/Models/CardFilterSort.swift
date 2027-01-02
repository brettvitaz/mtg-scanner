import Foundation

// MARK: - Sort

enum CardSortField: String, CaseIterable, Identifiable {
    case addedAt = "Date Added"
    case title = "Title"
    case edition = "Set"
    case collectorNumber = "Collector #"
    case rarity = "Rarity"
    case cardType = "Card Type"
    case colorIdentity = "Color Identity"
    case priceRetail = "Sell Price"
    case priceBuy = "Buy Price"

    var displayName: String {
        switch self {
        case .priceRetail: return "Retail Price"
        case .priceBuy: return "Buylist Price"
        default: return rawValue
        }
    }

    var id: String { rawValue }
}

enum SortDirection: String, CaseIterable, Identifiable {
    case descending = "Descending"
    case ascending = "Ascending"

    var id: String { rawValue }
}

struct CardSortOption: Equatable {
    var field: CardSortField
    var direction: SortDirection

    static let `default` = CardSortOption(field: .addedAt, direction: .descending)
}

// MARK: - Color Filter

enum ColorFilter: String, CaseIterable, Identifiable {
    case white = "W"
    case blue = "U"
    case black = "B"
    case red = "R"
    case green = "G"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .white: return "White"
        case .blue:  return "Blue"
        case .black: return "Black"
        case .red:   return "Red"
        case .green: return "Green"
        }
    }
}

// MARK: - Rarity Filter

enum RarityFilter: String, CaseIterable, Identifiable {
    case common
    case uncommon
    case rare
    case mythic

    var id: String { rawValue }

    var displayName: String {
        rawValue.capitalized
    }
}

// MARK: - Primary Card Type

private let knownPrimaryTypes = [
    "Creature", "Instant", "Sorcery", "Enchantment",
    "Artifact", "Planeswalker", "Land", "Battle"
]

func primaryCardType(from typeLine: String?) -> String {
    guard let typeLine else { return "Other" }
    for known in knownPrimaryTypes where typeLine.localizedCaseInsensitiveContains(known) {
        return known
    }
    return "Other"
}

// MARK: - Rarity Sort Order

private let raritySortOrder: [String: Int] = [
    "common": 0, "uncommon": 1, "rare": 2, "mythic": 3
]

// MARK: - FilterState

/// Every choice that decides which cards a list shows, and in what order.
/// Add new choices here, so that resetting and restoring cover them.
struct CardFilters: Equatable {
    var searchText: String = ""
    var selectedSets: Set<String> = []
    var selectedRarities: Set<RarityFilter> = []
    var foilOnly: Bool = false
    var ckBuyingOnly = false
    var lowConfidenceOnly = false
    var review: ScanReviewFilter?
    var selectedColors: Set<ColorFilter> = []
    var selectedCardTypes: Set<String> = []
    var priceRetailMin: Double?
    var priceRetailMax: Double?
    var priceBuyMin: Double?
    var priceBuyMax: Double?
    var sort: CardSortOption = .default
}

@Observable
@dynamicMemberLookup
final class CardFilterState {
    /// Keep a copy of this to go back to it later.
    var filters = CardFilters()

    subscript<Value>(dynamicMember field: WritableKeyPath<CardFilters, Value>) -> Value {
        get { filters[keyPath: field] }
        set { filters[keyPath: field] = newValue }
    }

    var isFilterActive: Bool {
        var unsorted = filters
        unsorted.sort = .default
        return unsorted != CardFilters()
    }

    var isActive: Bool { filters != CardFilters() }

    /// Like `isFilterActive`, without the search.
    var hasFilters: Bool { filters != searchAndSort }

    /// Keeps the search and the order.
    func resetFilters() { filters = searchAndSort }

    private var searchAndSort: CardFilters { CardFilters(searchText: self.searchText, sort: self.sort) }

    func reset() { filters = CardFilters() }

    func apply(to items: [CollectionItem]) -> [CollectionItem] {
        sorted(applyFilters(items))
    }

    private func applyFilters(_ items: [CollectionItem]) -> [CollectionItem] {
        var result = items

        result = applySearch(result)

        if !filters.selectedSets.isEmpty {
            result = result.filter { filters.selectedSets.contains($0.edition) }
        }

        if !filters.selectedRarities.isEmpty {
            let rarityValues = filters.selectedRarities.map(\.rawValue)
            result = result.filter { rarityValues.contains($0.rarity?.lowercased() ?? "") }
        }

        if filters.foilOnly { result = result.filter(\.foil) }
        if filters.ckBuyingOnly { result = result.filter { ($0.qtyBuying ?? 0) > 0 } }
        if filters.lowConfidenceOnly {
            result = result.filter { RecognizedCard.isLowConfidence($0.matchConfidence) }
        }

        if let review = filters.review { result = result.filter(review.includes) }

        result = applyColorFilter(result)

        if !filters.selectedCardTypes.isEmpty {
            result = result.filter { filters.selectedCardTypes.contains(primaryCardType(from: $0.typeLine)) }
        }

        return applyPriceFilters(result)
    }

    private func applySearch(_ items: [CollectionItem]) -> [CollectionItem] {
        guard !filters.searchText.isEmpty else { return items }
        return items.filter { item in
            item.title.localizedCaseInsensitiveContains(filters.searchText)
                || item.edition.localizedCaseInsensitiveContains(filters.searchText)
                || (item.setCode?.localizedCaseInsensitiveContains(filters.searchText) ?? false)
        }
    }

    private func applyColorFilter(_ items: [CollectionItem]) -> [CollectionItem] {
        guard !filters.selectedColors.isEmpty else { return items }
        let colorLetters = filters.selectedColors.map(\.rawValue)
        return items.filter { item in
            guard let identity = item.colorIdentity, !identity.isEmpty else { return false }
            let cardColors = identity.components(separatedBy: ",")
            return colorLetters.contains { cardColors.contains($0) }
        }
    }

    private func applyPriceFilters(_ items: [CollectionItem]) -> [CollectionItem] {
        var result = items
        if let min = filters.priceRetailMin { result = result.filter { parsePrice($0.priceRetail) >= min } }
        if let max = filters.priceRetailMax { result = result.filter { parsePrice($0.priceRetail) <= max } }
        if let min = filters.priceBuyMin { result = result.filter { parsePrice($0.priceBuy) >= min } }
        if let max = filters.priceBuyMax { result = result.filter { parsePrice($0.priceBuy) <= max } }
        return result
    }

    private func sorted(_ items: [CollectionItem]) -> [CollectionItem] {
        let ascending = filters.sort.direction == .ascending
        return items.sorted { a, b in
            let less: Bool
            switch filters.sort.field {
            case .addedAt:
                less = a.addedAt < b.addedAt
            case .title:
                less = a.title.localizedCompare(b.title) == .orderedAscending
            case .edition:
                less = a.edition.localizedCompare(b.edition) == .orderedAscending
            case .collectorNumber:
                less = compareCollectorNumbers(a.collectorNumber, b.collectorNumber)
            case .rarity:
                let ra = raritySortOrder[a.rarity?.lowercased() ?? ""] ?? -1
                let rb = raritySortOrder[b.rarity?.lowercased() ?? ""] ?? -1
                less = ra < rb
            case .cardType:
                let ta = primaryCardType(from: a.typeLine)
                let tb = primaryCardType(from: b.typeLine)
                less = ta.localizedCompare(tb) == .orderedAscending
            case .colorIdentity:
                less = (a.colorIdentity ?? "").localizedCompare(b.colorIdentity ?? "") == .orderedAscending
            case .priceRetail:
                less = parsePrice(a.priceRetail) < parsePrice(b.priceRetail)
            case .priceBuy:
                less = parsePrice(a.priceBuy) < parsePrice(b.priceBuy)
            }
            return ascending ? less : !less
        }
    }
}

// MARK: - Helpers

private func parsePrice(_ value: String?) -> Double {
    guard let value else { return 0 }
    let stripped = value.replacingOccurrences(of: "$", with: "").trimmingCharacters(in: .whitespaces)
    return Double(stripped) ?? 0
}

private func compareCollectorNumbers(_ a: String?, _ b: String?) -> Bool {
    // Extract only the leading numeric component (before any '/' or non-digit)
    func leadingInt(_ s: String?) -> Int {
        guard let s else { return Int.max }
        let digits = s.prefix(while: { $0.isNumber })
        return Int(digits) ?? Int.max
    }
    let numA = leadingInt(a)
    let numB = leadingInt(b)
    if numA != numB { return numA < numB }
    return (a ?? "").localizedCompare(b ?? "") == .orderedAscending
}
