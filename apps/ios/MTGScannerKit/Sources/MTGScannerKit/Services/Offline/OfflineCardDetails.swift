  import Foundation
  import SwiftData

  /// What the server adds to a recognized card, kept in the app so that local results are saved the same way.
  struct OfflineCardDetails: Sendable {
    let setCode: String?
    let setName: String?
    let rarity: String?
    let typeLine: String?
    let oracleText: String?
    let manaCost: String?
    let power: String?
    let toughness: String?
    let loyalty: String?
    let defense: String?
    let colorIdentity: String?
    let cardKingdomUrl: String?
    let cardKingdomFoilUrl: String?

    func cardKingdomLink(foil: Bool) -> String? {
      foil ? cardKingdomFoilUrl ?? cardKingdomUrl : cardKingdomUrl
    }

    final class Table {
      static let fileName = "details.sqlite"

      private let file: SQLiteFile

      init(url: URL) throws { file = try SQLiteFile(url: url, readOnly: true) }

      static func bundled(_ bundle: Bundle = .main) -> Table? {
        guard let url = bundle.url(forResource: "OfflineRecognition/\(fileName)", withExtension: nil) else {
          return nil
        }
        return try? Table(url: url)
      }

      /// The rules text and types of the printings that `include` accepts, by printing.
      func rulesTexts(where include: (String) -> Bool) throws -> [String: String] {
        let texts = try file.rows("SELECT id, oracle_text, type_line FROM details") { row -> (String, String)? in
          guard let id = row.text(0), include(id) else { return nil }
          return (id, [row.text(1), row.text(2)].compactMap(\.self).joined(separator: " "))
        }
        return Dictionary(uniqueKeysWithValues: texts.compactMap(\.self))
      }

      func details(id: String) -> OfflineCardDetails? {
        let columns = """
          set_code, set_name, rarity, type_line, oracle_text, mana_cost, power, toughness, loyalty, defense,
          color_identity, card_kingdom_url, card_kingdom_foil_url
          """
        return try? file.rows("SELECT \(columns) FROM details WHERE id = ?", [id.lowercased()]) { row in
          OfflineCardDetails(
            setCode: row.text(0), setName: row.text(1), rarity: row.text(2), typeLine: row.text(3),
            oracleText: row.text(4), manaCost: row.text(5), power: row.text(6), toughness: row.text(7),
            loyalty: row.text(8), defense: row.text(9), colorIdentity: row.text(10),
            cardKingdomUrl: row.text(11), cardKingdomFoilUrl: row.text(12))
        }.first
      }
    }
  }

  // MARK: - Cards saved by earlier builds

#if DEBUG
  extension OfflineCardDetails {
    @MainActor
    static func completeSavedCards(in context: ModelContext) {
      guard let table = Table.bundled() else { return }
      do {
        try completeSavedCards(in: context, from: table, log: .standard)
        if ProcessInfo.processInfo.arguments.contains(restoreMarksArgument) {
          try restoreUncertainMarks(in: context, log: .standard)
        }
      } catch {
        print("[Offline details] Could not complete saved cards: \(error)")
      }
    }

    /// Launch with this once after a build without the mark opened the store, which erases every mark.
    static let restoreMarksArgument = "--restore-uncertain-marks"

    /// Marks the cards whose logged scan was unsure again. Skips cards given another printing since.
    @MainActor
    @discardableResult
    static func restoreUncertainMarks(in context: ModelContext, log: OfflineRunLog) throws -> Int {
      let unsureScans = log.unsureScans()
      let items = try context.fetch(
        FetchDescriptor<CollectionItem>(predicate: #Predicate { $0.resultScanJPEG != nil && !$0.isPrintingUncertain }))
      let lost = items.filter { item in
        item.resultScanJPEG.flatMap { unsureScans[$0] }.map { $0 == item.scryfallId } ?? false
      }
      lost.forEach { $0.isPrintingUncertain = true }
      if !lost.isEmpty { try context.save() }
      return lost.count
    }

    /// Earlier builds saved local results without a set name or details. Fills in only what is
    /// missing, so quantities, prices, finishes and the person's own edits stay as they are.
    @MainActor
    @discardableResult
    static func completeSavedCards(
      in context: ModelContext, from table: Table, log: OfflineRunLog?
    ) throws -> Int {
      let query = FetchDescriptor<CollectionItem>(
        predicate: #Predicate { $0.edition == "Unknown" && $0.scryfallId != nil })
      let items = try context.fetch(query)
      let unsureScans = items.isEmpty ? [:] : log?.unsureScans() ?? [:]
      var completed = 0
      for item in items {
        guard let details = item.scryfallId.flatMap(table.details), let setName = details.setName else { continue }
        item.edition = setName
        item.complete(with: details)
        if let scan = item.resultScanJPEG { item.isPrintingUncertain = unsureScans[scan] != nil }
        completed += 1
      }
      if completed > 0 { try context.save() }
      return completed
    }
  }

  extension CollectionItem {
    fileprivate func complete(with details: OfflineCardDetails) {
      setCode = details.setCode ?? setCode
      rarity = rarity ?? details.rarity
      typeLine = typeLine ?? details.typeLine
      oracleText = oracleText ?? details.oracleText
      manaCost = manaCost ?? details.manaCost
      power = power ?? details.power
      toughness = toughness ?? details.toughness
      loyalty = loyalty ?? details.loyalty
      defense = defense ?? details.defense
      colorIdentity = colorIdentity ?? details.colorIdentity
      cardKingdomUrl = cardKingdomUrl ?? details.cardKingdomLink(foil: foil)
      imageUrl = imageUrl ?? scryfallId.flatMap(CardArtwork.link)
      setSymbolUrl = setSymbolUrl ?? setCode.map(CardArtwork.setSymbolLink)
    }
  }
#endif
