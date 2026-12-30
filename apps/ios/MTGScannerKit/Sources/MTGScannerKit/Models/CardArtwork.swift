import Foundation

/// Where a card's picture comes from. Cards recognized on the phone carry only a Scryfall ID,
/// so their link is built from it instead of coming from the server.
enum CardArtwork {
    static func url(saved: String?, scryfallId: String?) -> URL? {
        if let saved, !saved.isEmpty { return URL(string: saved) }
        guard let id = scryfallId.flatMap(UUID.init(uuidString:)) else { return nil }
        return URL(string: "https://api.scryfall.com/cards/\(id.uuidString.lowercased())?format=image&version=normal")
    }
}

extension CollectionItem {
    var artworkURL: URL? { CardArtwork.url(saved: imageUrl, scryfallId: scryfallId) }
}

extension CardPrinting {
    var artworkURL: URL? { CardArtwork.url(saved: imageUrl, scryfallId: scryfallId) }
}
