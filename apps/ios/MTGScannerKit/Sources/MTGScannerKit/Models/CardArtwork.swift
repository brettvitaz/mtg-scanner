import Foundation

/// Where a card's picture comes from. Cards recognized on the phone carry only a Scryfall ID,
/// so their link is built from it instead of coming from the server.
enum CardArtwork {
    static func url(saved: String?, scryfallId: String?) -> URL? {
        if let saved, !saved.isEmpty { return URL(string: saved) }
        return scryfallId.flatMap(link).flatMap(URL.init(string:))
    }

    static func link(scryfallId: String) -> String? {
        guard let id = UUID(uuidString: scryfallId) else { return nil }
        return "https://api.scryfall.com/cards/\(id.uuidString.lowercased())?format=image&version=normal"
    }

    /// The picture itself, without the lookup above, which allows only a few requests a second.
    static func pictureURL(scryfallId: String) -> URL? {
        guard let id = UUID(uuidString: scryfallId)?.uuidString.lowercased() else { return nil }
        let folders = id.prefix(2).map(String.init).joined(separator: "/")
        return URL(string: "https://cards.scryfall.io/normal/front/\(folders)/\(id).jpg")
    }

    static func setSymbolLink(setCode: String) -> String {
        "https://svgs.scryfall.io/sets/\(setCode.lowercased()).svg"
    }
}

extension CollectionItem {
    var artworkURL: URL? { CardArtwork.url(saved: imageUrl, scryfallId: scryfallId) }
}

extension CardPrinting {
    var artworkURL: URL? { CardArtwork.url(saved: imageUrl, scryfallId: scryfallId) }
}
