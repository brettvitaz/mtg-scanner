  import Foundation

  /// Card names and printings from the bundled card data, for adding and correcting cards.
  /// Every answer throws `OfflineError.missingAssets` when the app was built without the data.
  actor OfflinePrintings {
    static let shared = OfflinePrintings(root: Bundle.main.resourceURL?.appendingPathComponent("OfflineRecognition"))

    private struct Contents {
      let rows: [String: [OfflineCatalogRow]]
      let names: [Name]
      let details: OfflineCardDetails.Table?
    }

    private struct Name {
      let name: String
      let key: String
      /// Without apostrophes, which people leave out.
      let words: String
    }

    private let root: URL?
    private lazy var contents = Self.load(root)

    init(root: URL?) { self.root = root }

    /// Empty for an unknown card.
    func printings(of name: String) throws -> [CardPrinting] {
      guard let contents else { throw OfflineError.missingAssets }
      return contents.rows[Self.key(name), default: []].sorted(by: Self.isListedFirst).map { row in
        row.printing(details: contents.details?.details(id: row.id))
      }
    }

    /// Names that contain every word of the query, in any order. Those starting with the whole query come first,
    /// then those containing it.
    func names(matching query: String, limit: Int = 20) throws -> [String] {
      guard let contents else { throw OfflineError.missingAssets }
      let key = Self.key(query).trimmingCharacters(in: .whitespacesAndNewlines)
      let words = Self.words(key).split(separator: " ")
      guard !words.isEmpty else { return [] }
      var groups = [[String]](repeating: [], count: 3)
      for name in contents.names where words.allSatisfy({ name.words.contains($0) }) {
        groups[name.key.hasPrefix(key) ? 0 : name.key.contains(key) ? 1 : 2].append(name.name)
      }
      return Array(groups.joined().prefix(limit))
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

    private static func words(_ key: String) -> String {
      key.replacingOccurrences(of: "'", with: "")
        .components(separatedBy: .alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func load(_ root: URL?) -> Contents? {
      guard let root, let catalog = try? OfflineAssets.load([OfflineCatalogRow].self, "catalog.json", root) else {
        return nil
      }
      var rows = [String: [OfflineCatalogRow]]()
      for row in catalog {
        for alias in Set(row.aliases.map(key)) { rows[alias, default: []].append(row) }
      }
      let names = Set(catalog.map(\.name)).sorted().map { name in
        let key = key(name)
        return Name(name: name, key: key, words: words(key))
      }
      return Contents(
        rows: rows, names: names,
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
