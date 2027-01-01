#if DEBUG
  import Foundation

  /// World Championship decks and the Pro Tour Collector Set copy ordinary cards down to the set symbol and number.
  /// Only their gold border differs, and it is brighter and yellower than wood or the frame of a gold card.
  enum OfflineGoldBorder {
    /// Reached by 98% of 3,960 altered pictures of gold borders, and by none of 24,864 of other borders or 530 scans.
    static let seen = 0.6
    /// Below this the border counts as another color. A tight crop of a gold card reached 0.41.
    static let absent = 0.5

    private static let columns = 100
    private static let rows = 140

    /// The share of gold from 0 to 1 on the second weakest side, because glare or a loose crop can spoil one side.
    /// Nil for a sideways crop.
    static func score(_ card: OfflinePixels) -> Double? {
      guard card.width >= columns, card.height >= rows, card.width <= card.height else { return nil }
      let sides = [
        (1..<4, 14..<126), (96..<99, 14..<126), (10..<90, 1..<4), (10..<90, 136..<139)
      ]
      return sides.map { share(of: card, columns: $0.0, rows: $0.1) }.sorted()[1]
    }

    private static func share(of card: OfflinePixels, columns: Range<Int>, rows: Range<Int>) -> Double {
      let gold = rows.reduce(0) { count, row in
        count + columns.filter { isGold(average(of: card, column: $0, row: row)) }.count
      }
      return Double(gold) / Double(columns.count * rows.count)
    }

    private static func average(of card: OfflinePixels, column: Int, row: Int) -> [Double] {
      let horizontal = column * card.width / columns..<(column + 1) * card.width / columns
      let vertical = row * card.height / rows..<(row + 1) * card.height / rows
      var sums = [0.0, 0.0, 0.0]
      for y in vertical {
        for x in horizontal {
          for channel in 0..<3 { sums[channel] += Double(card.rgba[(y * card.width + x) * 4 + channel]) }
        }
      }
      return sums.map { $0 / Double(horizontal.count * vertical.count) }
    }

    private static func isGold(_ color: [Double]) -> Bool {
      let (red, green, blue) = (color[0], color[1], color[2])
      guard red > 70, red >= green, green > blue else { return false }
      let hue = 60 * (green - blue) / (red - blue)
      return (30..<54).contains(hue) && (0.33..<0.72).contains((red - blue) / red)
    }
  }

  extension OfflineCatalogRow {
    /// True for cards from World Championship decks and the Pro Tour Collector Set.
    var hasGoldBorder: Bool {
      ["ptc", "wc97", "wc98", "wc99", "wc00", "wc01", "wc02", "wc03", "wc04"].contains(set.lowercased())
    }
  }
#endif
