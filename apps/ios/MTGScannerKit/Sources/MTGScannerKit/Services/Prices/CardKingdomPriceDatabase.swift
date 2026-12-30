import Foundation
import SQLite3

enum CardKingdomPriceError: Error, Equatable {
    case notListed, badResponse, emptyFile, database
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
    /// Tells SQLite to copy bound text.
    private static let copied = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private let handle: OpaquePointer

    init(url: URL) throws {
        var opened: OpaquePointer?
        guard sqlite3_open_v2(url.path, &opened, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK,
              let opened else {
            sqlite3_close(opened)
            throw CardKingdomPriceError.database
        }
        handle = opened
    }

    deinit { sqlite3_close(handle) }

    // MARK: - Reading

    func price(scryfallId: String, isFoil: Bool) -> CardPrice? {
        let query = "SELECT retail, stock, buy, wanted, url FROM prices WHERE id = ? AND foil = ?"
        return try? rows(query, [scryfallId.lowercased(), isFoil ? 1 : 0]) { row in
            CardPrice(
                priceRetail: Self.text(row, 0), qtyRetail: Self.integer(row, 1), priceBuy: Self.text(row, 2),
                qtyBuying: Self.integer(row, 3), url: Self.text(row, 4).map { Self.site + $0 })
        }.first
    }

    var version: Version? {
        try? rows("SELECT etag, updated, checked FROM version", []) { row in
            Version(
                etag: Self.text(row, 0),
                updatedAt: Self.integer(row, 1).map { Date(timeIntervalSince1970: Double($0)) },
                checkedAt: Date(timeIntervalSince1970: Double(Self.integer(row, 2) ?? 0)))
        }.first
    }

    // MARK: - Writing

    func confirm(at date: Date) throws {
        try rows("UPDATE version SET checked = ?", [Int(date.timeIntervalSince1970)]) { _ in }
    }

    /// Reads Card Kingdom's file and writes a new database at `url`.
    static func build(from file: URL, version: Version, at url: URL) throws {
        let products = try JSONDecoder().decode(ProductList.self, from: Data(contentsOf: file, options: .mappedIfSafe))
            .data.compactMap(\.product)
        guard !products.isEmpty else { throw CardKingdomPriceError.emptyFile }
        let database = try CardKingdomPriceDatabase(url: url)
        try database.run("""
            CREATE TABLE prices (id TEXT, foil INTEGER, retail TEXT, stock INTEGER, buy TEXT, wanted INTEGER,
                url TEXT, PRIMARY KEY (id, foil)) WITHOUT ROWID;
            CREATE TABLE version (etag TEXT, updated INTEGER, checked INTEGER);
            BEGIN;
            """)
        try database.insert(products)
        try database.rows("INSERT INTO version VALUES (?, ?, ?)", [
            version.etag, version.updatedAt.map { Int($0.timeIntervalSince1970) },
            Int(version.checkedAt.timeIntervalSince1970)
        ]) { _ in }
        try database.run("COMMIT;")
    }

    /// A few variations share one Scryfall ID. The first listed one counts, as it does on the server.
    private func insert(_ products: [Product]) throws {
        let statement = try prepare("INSERT OR IGNORE INTO prices VALUES (?, ?, ?, ?, ?, ?, ?)")
        defer { sqlite3_finalize(statement) }
        for product in products {
            guard let id = product.id, !id.isEmpty else { continue }
            Self.bind([
                id.lowercased(), product.foil == "true" ? 1 : 0, product.retail, product.stock, product.buy,
                product.wanted, product.url
            ], to: statement)
            guard sqlite3_step(statement) == SQLITE_DONE else { throw CardKingdomPriceError.database }
            sqlite3_reset(statement)
        }
    }

    // MARK: - SQLite

    private func run(_ script: String) throws {
        guard sqlite3_exec(handle, script, nil, nil, nil) == SQLITE_OK else { throw CardKingdomPriceError.database }
    }

    private func prepare(_ query: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, query, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw CardKingdomPriceError.database
        }
        return statement
    }

    @discardableResult
    private func rows<Row>(_ query: String, _ values: [Any?], read: (OpaquePointer) -> Row) throws -> [Row] {
        let statement = try prepare(query)
        defer { sqlite3_finalize(statement) }
        Self.bind(values, to: statement)
        var found = [Row]()
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: found.append(read(statement))
            case SQLITE_DONE: return found
            default: throw CardKingdomPriceError.database
            }
        }
    }

    private static func bind(_ values: [Any?], to statement: OpaquePointer) {
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case let text as String: sqlite3_bind_text(statement, position, text, -1, copied)
            case let number as Int: sqlite3_bind_int64(statement, position, Int64(number))
            default: sqlite3_bind_null(statement, position)
            }
        }
    }

    private static func text(_ row: OpaquePointer, _ column: Int32) -> String? {
        sqlite3_column_text(row, column).map { String(cString: $0) }
    }

    private static func integer(_ row: OpaquePointer, _ column: Int32) -> Int? {
        sqlite3_column_type(row, column) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(row, column))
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

        enum CodingKeys: String, CodingKey {
            case id = "scryfall_id", foil = "is_foil", retail = "price_retail", stock = "qty_retail"
            case buy = "price_buy", wanted = "qty_buying", url
        }
    }
}
