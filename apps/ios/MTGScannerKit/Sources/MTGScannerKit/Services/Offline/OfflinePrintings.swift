#if DEBUG
  import Foundation

  /// Card names and printings from the bundled card data, so cards can be corrected without the server.
  /// Every answer is nil when the data is missing or does not know the card.
  actor OfflinePrintings {
    static let shared = OfflinePrintings(root: Bundle.main.resourceURL?.appendingPathComponent("OfflineRecognition"))

    private struct Contents {
      let rows: [String: [OfflineCatalogRow]]
      let names: [String]
      let details: OfflineCardDetails.Table?
    }

    private let root: URL?
    private lazy var contents = Self.load(root)

    init(root: URL?) { self.root = root }

    func printings(of name: String) -> [CardPrinting]? {
      guard let contents, let rows = contents.rows[Self.key(name)] else { return nil }
      return rows.sorted(by: Self.isListedFirst).map { row in
        row.printing(details: contents.details?.details(id: row.id))
      }
    }

    func names(matching query: String, limit: Int = 20) -> [String]? {
      guard let contents else { return nil }
      let key = Self.key(query)
      let found = contents.names.filter { Self.key($0).contains(key) }
      let starting = found.filter { Self.key($0).hasPrefix(key) }
      let others = found.filter { !Self.key($0).hasPrefix(key) }
      return Array((starting + others).prefix(limit))
    }

    /// Newest first, with oversized cards, tokens and the like at the end.
    private static func isListedFirst(_ left: OfflineCatalogRow, _ right: OfflineCatalogRow) -> Bool {
      if left.odd != right.odd { return right.odd }
      if left.year != right.year { return left.year > right.year }
      if left.set != right.set { return left.set < right.set }
      return left.collectorNumber.localizedStandardCompare(right.collectorNumber) == .orderedAscending
    }

    private static func key(_ name: String) -> String {
      name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        .replacingOccurrences(of: "’", with: "'")
    }

    private static func load(_ root: URL?) -> Contents? {
      guard let root, let catalog = try? OfflineAssets.load([OfflineCatalogRow].self, "catalog.json", root) else {
        return nil
      }
      var rows = [String: [OfflineCatalogRow]]()
      for row in catalog {
        for alias in Set(row.aliases.map(key)) { rows[alias, default: []].append(row) }
      }
      return Contents(
        rows: rows, names: Set(catalog.map(\.name)).sorted(),
        details: try? .init(url: root.appendingPathComponent(OfflineCardDetails.Table.fileName)))
    }
  }

  extension OfflineCatalogRow {
    fileprivate func printing(details: OfflineCardDetails?) -> CardPrinting {
      CardPrinting(
        name: name, setCode: details?.setCode ?? set.uppercased(), setName: details?.setName,
        collectorNumber: collectorNumber, rarity: details?.rarity, typeLine: details?.typeLine,
        oracleText: details?.oracleText, manaCost: details?.manaCost, power: details?.power,
        toughness: details?.toughness, loyalty: details?.loyalty, defense: details?.defense, scryfallId: id,
        imageUrl: CardArtwork.link(scryfallId: id), setSymbolUrl: CardArtwork.setSymbolLink(setCode: set),
        cardKingdomUrl: details?.cardKingdomUrl, cardKingdomFoilUrl: details?.cardKingdomFoilUrl,
        colorIdentity: details?.colorIdentity, finishes: foil.map { $0 ? "foil" : "nonfoil" })
    }
  }
#endif
