import Foundation

enum CardKingdomPriceError: Error, Equatable {
    case badResponse, emptyFile
}

/// A compact copy of Card Kingdom's price list, looked up by Scryfall ID and finish.
final class CardKingdomPriceDatabase {
    struct Version: Equatable, Sendable {
        var etag: String?
        /// When Card Kingdom made the file.
        var updatedAt: Date?
        /// When the site last confirmed that this copy is current.
        var checkedAt: Date
    }

    private static let site = "https://www.cardkingdom.com/"
    private let file: SQLiteFile

    init(url: URL) throws { file = try SQLiteFile(url: url) }

    // MARK: - Reading

    /// `nil` means the card isn't listed. A failed read throws, so it can't pass for a missing price.
    func price(scryfallId: String, finish: CardFinish) throws -> CardPrice? {
        // A printing that comes only in etched is saved as foil, so foil falls back to the etched product.
        let last = finish == .foil ? CardFinish.etched : finish
        let query = """
            SELECT retail, stock, buy, wanted, url FROM prices WHERE id = ? AND foil BETWEEN ? AND ?
            ORDER BY foil LIMIT 1
            """
        return try file.rows(query, [scryfallId.lowercased(), Self.code(finish), Self.code(last)]) { row in
            CardPrice(
                priceRetail: row.text(0), qtyRetail: row.integer(1), priceBuy: row.text(2),
                qtyBuying: row.integer(3), url: row.text(4).map { Self.site + $0 })
        }.first
    }

    /// How a finish is stored.
    private static func code(_ finish: CardFinish) -> Int {
        switch finish {
        case .nonFoil: 0
        case .foil: 1
        case .etched: 2
        }
    }

    var version: Version? {
        try? file.rows("SELECT etag, updated, checked FROM version", []) { row in
            Version(
                etag: row.text(0),
                updatedAt: row.integer(1).map { Date(timeIntervalSince1970: Double($0)) },
                checkedAt: Date(timeIntervalSince1970: Double(row.integer(2) ?? 0)))
        }.first
    }

    // MARK: - Writing

    func confirm(at date: Date) throws {
        try file.rows("UPDATE version SET checked = ?", [Int(date.timeIntervalSince1970)]) { _ in }
    }

    /// Reads Card Kingdom's file and writes a new database at `url`.
    static func build(from download: URL, version: Version, at url: URL) throws {
        let data = try Data(contentsOf: download, options: .mappedIfSafe)
        let products = try JSONDecoder().decode(ProductList.self, from: data).data.compactMap(\.product)
        guard !products.isEmpty else { throw CardKingdomPriceError.emptyFile }
        let database = try SQLiteFile(url: url)
        try database.run("""
            CREATE TABLE prices (id TEXT, foil INTEGER, retail TEXT, stock INTEGER, buy TEXT, wanted INTEGER,
                url TEXT, PRIMARY KEY (id, foil)) WITHOUT ROWID;
            CREATE TABLE version (etag TEXT, updated INTEGER, checked INTEGER);
            BEGIN;
            """)
        // A few variations share one Scryfall ID. The first listed one counts, as it does on the server.
        let query = "INSERT OR IGNORE INTO prices VALUES (?, ?, ?, ?, ?, ?, ?)"
        try database.insert(query, products.lazy.compactMap {
            guard let id = $0.id, !id.isEmpty else { return nil }
            return [id.lowercased(), code($0.finish), $0.retail, $0.stock, $0.buy, $0.wanted, $0.url]
        })
        try database.rows("INSERT INTO version VALUES (?, ?, ?)", [
            version.etag, version.updatedAt.map { Int($0.timeIntervalSince1970) },
            Int(version.checkedAt.timeIntervalSince1970)
        ]) { _ in }
        try database.run("COMMIT;")
    }

    // MARK: - Card Kingdom's file

    private struct ProductList: Decodable {
        let data: [Entry]
    }

    /// One unreadable product must not cost the whole list.
    private struct Entry: Decodable {
        let product: Product?

        init(from decoder: Decoder) throws { product = try? Product(from: decoder) }
    }

    private struct Product: Decodable {
        let id: String?
        let foil: String?
        let retail: String?
        let stock: Int?
        let buy: String?
        let wanted: Int?
        let url: String

        /// Only the link names etched products, and some of them aren't marked as foil.
        var finish: CardFinish {
            if url.contains("foil-etched") { return .etched }
            return foil == "true" ? .foil : .nonFoil
        }

        enum CodingKeys: String, CodingKey {
            case id = "scryfall_id", foil = "is_foil", retail = "price_retail", stock = "qty_retail"
            case buy = "price_buy", wanted = "qty_buying", url
        }
    }
}
