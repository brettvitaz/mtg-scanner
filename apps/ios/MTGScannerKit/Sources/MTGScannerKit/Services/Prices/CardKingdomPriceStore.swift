import Foundation
import OSLog

/// Keeps Card Kingdom's public price list on the phone, so prices work without a signal.
/// The list is checked about once a day and downloaded only when it has changed.
actor CardKingdomPriceStore {
    typealias Fetch = @Sendable (URLRequest) async throws -> (URL, URLResponse)

    static let source = URL(string: "https://www.cardkingdom.com/assets/json/product_catalog.json")
        ?? URL(fileURLWithPath: "/")
    private static let checkInterval: TimeInterval = 24 * 3600
    private static let retryInterval: TimeInterval = 30 * 60

    private let directory: URL
    private let fetch: Fetch
    private let log = Logger(subsystem: "MTGScanner", category: "Prices")
    private var database: CardKingdomPriceDatabase?
    private var version: CardKingdomPriceDatabase.Version?
    private var nextAttempt = Date.distantPast
    private var failedOnlyOnWiFi = false
    /// When a list arrived that couldn't be read. Saved, so a restart doesn't download it again.
    private var unreadableAt: Date?
    private var isUpdating = false
    /// Goes up with each new list, even when the file's date is missing or unchanged.
    private(set) var installCount = 0

    init(
        directory: URL = .applicationSupportDirectory.appending(path: "CardKingdomPrices"),
        fetch: @escaping Fetch = { try await URLSession.shared.download(for: $0) }
    ) {
        self.directory = directory
        self.fetch = fetch
        unreadableAt = (try? String(contentsOf: Self.unreadableFile(in: directory), encoding: .utf8))
            .flatMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:))
        if FileManager.default.fileExists(atPath: Self.file(in: directory).path),
           let saved = try? CardKingdomPriceDatabase(url: Self.file(in: directory)), let version = saved.version {
            database = saved
            self.version = version
        }
    }

    var hasPrices: Bool { database != nil }

    /// When Card Kingdom made the list that is in use.
    var updatedAt: Date? { version?.updatedAt }

    func price(scryfallId: String, finish: CardFinish) throws -> CardPrice? {
        try database?.price(scryfallId: scryfallId, finish: finish)
    }

    /// Prices by item ID, all from the same list. Nil until a list is on the phone.
    /// Unlisted cards get an empty price. Cards that can't be looked up are left out, so they keep the price they have.
    func prices(for requests: [PriceFetchRequest]) -> [UUID: CardPrice]? {
        guard let database else { return nil }
        var prices = [UUID: CardPrice]()
        for request in requests {
            do {
                let price = try request.scryfallId.flatMap {
                    try database.price(scryfallId: $0, finish: request.finish)
                }
                prices[request.id] = price ?? .unlisted
            } catch {
                log.error("Price lookup failed: \(String(describing: error), privacy: .public)")
            }
        }
        return prices
    }

    /// A failed update keeps the last copy and is tried again later.
    func updateIfNeeded(onlyOnWiFi: Bool = false, now: Date = .now) async {
        // The setting was turned off, so a download that had no Wi-Fi can run right away.
        if failedOnlyOnWiFi, !onlyOnWiFi { nextAttempt = .distantPast }
        let lastCheck = [version?.checkedAt, unreadableAt].compactMap { $0 }.max()
        let due = lastCheck?.addingTimeInterval(Self.checkInterval) ?? .distantPast
        guard !isUpdating, now >= due, now >= nextAttempt else { return }
        isUpdating = true
        defer { isUpdating = false }
        do {
            try await update(onlyOnWiFi: onlyOnWiFi, now: now)
        } catch {
            nextAttempt = now.addingTimeInterval(Self.retryInterval)
            failedOnlyOnWiFi = onlyOnWiFi
            log.info("Price update skipped: \(String(describing: error), privacy: .public)")
        }
    }

    private func update(onlyOnWiFi: Bool, now: Date) async throws {
        var request = URLRequest(url: Self.source, cachePolicy: .reloadIgnoringLocalCacheData)
        request.allowsCellularAccess = !onlyOnWiFi
        // Hotspots, which are Wi-Fi to the phone but use another phone's mobile data.
        request.allowsExpensiveNetworkAccess = !onlyOnWiFi
        // Low Data Mode.
        request.allowsConstrainedNetworkAccess = false
        if let etag = version?.etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let (download, response) = try await fetch(request)
        defer { try? FileManager.default.removeItem(at: download) }
        guard let response = response as? HTTPURLResponse else { throw CardKingdomPriceError.badResponse }
        if response.statusCode == 304, let database {
            try database.confirm(at: now)
            version?.checkedAt = now
            return
        }
        guard response.statusCode == 200 else { throw CardKingdomPriceError.badResponse }
        let latest = CardKingdomPriceDatabase.Version(
            etag: response.value(forHTTPHeaderField: "Etag"),
            updatedAt: response.value(forHTTPHeaderField: "Last-Modified").flatMap(Self.date), checkedAt: now)
        do {
            try await install(download, version: latest)
        } catch {
            unreadableAt = now
            try? String(now.timeIntervalSince1970)
                .write(to: Self.unreadableFile(in: directory), atomically: true, encoding: .utf8)
            throw error
        }
    }

    /// Builds the new list beside the old one, which stays in use until the new one is complete.
    private func install(_ download: URL, version latest: CardKingdomPriceDatabase.Version) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        let draft = directory.appending(path: "draft-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: draft) }
        try await Task.detached(priority: .utility) {
            try CardKingdomPriceDatabase.build(from: download, version: latest, at: draft)
        }.value
        let file = Self.file(in: directory)
        _ = try FileManager.default.replaceItemAt(file, withItemAt: draft)
        database = try CardKingdomPriceDatabase(url: file)
        version = latest
        installCount += 1
    }

    private static func file(in directory: URL) -> URL { directory.appending(path: "prices.sqlite") }

    private static func unreadableFile(in directory: URL) -> URL { directory.appending(path: "unreadable-at.txt") }

    private static func date(_ header: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: header)
    }
}
