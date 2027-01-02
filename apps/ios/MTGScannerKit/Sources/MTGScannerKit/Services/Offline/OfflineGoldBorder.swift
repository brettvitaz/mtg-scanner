import Foundation

  /// World Championship decks and the Pro Tour Collector Set copy ordinary cards down to the set symbol and number.
  /// Only their gold border differs. A light wooden table and the frame of a gold card have the same color, so the
  /// place of the gold band and what lies inside it count too.
  enum OfflineGoldBorder {
    enum Reading: String, Codable {
      /// A gold band at the edge with the card's frame right inside it.
      case gold
      /// A gold band farther in: a loose crop of a gold border, or a tight crop of a gold frame.
      case deep
      /// A gold band with a black or white one inside it: an ordinary card on wood, or a gold border and a dark frame.
      case enclosed
      case other
    }

    /// The share of gold that a band needs along a side.
    private static let seen = 0.6
    private static let possible = 0.5
    /// A black or white border fills more of a side than this; a frame seldom does.
    private static let flat = 0.7
    /// Where a band of two cells can start. A card's own frame starts at the fifth cell in a tight crop.
    private static let edgeStarts = 1...3
    private static let deepStarts = 1...5
    private static let columns = 100
    private static let rows = 140

    /// Nil for a sideways or tiny crop.
    static func read(_ card: OfflinePixels) -> Reading? {
      guard let sides = sides(of: card) else { return nil }
      if share(sides, starts: edgeStarts) >= seen { return .gold }
      if share(sides, starts: deepStarts) >= possible { return .deep }
      return share(sides, starts: deepStarts, allowsEnclosed: true) >= possible ? .enclosed : .other
    }

    // MARK: - Bands

    private static func sides(of card: OfflinePixels) -> [[Line]]? {
      cells(of: card)?.map { $0.map(Line.init) }
    }

    /// The average colors in the twelve outermost lines of each side, from the edge inward, without the corners.
    /// Nil for a sideways or tiny crop.
    static func cells(of card: OfflinePixels) -> [[[[Double]]]]? {
      guard card.width >= columns, card.height >= rows, card.width <= card.height else { return nil }
      return Side.allCases.map { side in (0...11).map { line(of: card, side: side, depth: $0) } }
    }

    private enum Side: CaseIterable { case left, right, top, bottom }

    /// How much of one line along a side has each color.
    private struct Line {
      let gold: Double
      let dark: Double
      let white: Double

      init(_ colors: [[Double]]) {
        gold = share(of: colors, where: isGold)
        dark = share(of: colors, where: isDark)
        white = share(of: colors, where: isWhite)
      }
    }

    static func share(of colors: [[Double]], where matches: ([Double]) -> Bool) -> Double {
      Double(colors.count(where: matches)) / Double(colors.count)
    }

    /// The best band of the second weakest side, because glare or a loose crop can spoil one side.
    private static func share(_ sides: [[Line]], starts: ClosedRange<Int>, allowsEnclosed: Bool = false) -> Double {
      sides.map { lines in
        starts.map { start -> Double in
          // One line alone can be a mix of two colors or the thin edge of a frame.
          let isEnclosed = (start + 2...start + 5).contains {
            min(lines[$0].dark, lines[$0 + 1].dark) >= flat || min(lines[$0].white, lines[$0 + 1].white) >= flat
          }
          return isEnclosed && !allowsEnclosed ? 0 : min(lines[start].gold, lines[start + 1].gold)
        }.max() ?? 0
      }.sorted()[1]
    }

    private static func line(of card: OfflinePixels, side: Side, depth: Int) -> [[Double]] {
      let cells: [(column: Int, row: Int)] = switch side {
      case .left: (14..<126).map { (depth, $0) }
      case .right: (14..<126).map { (columns - 1 - depth, $0) }
      case .top: (10..<90).map { ($0, depth) }
      case .bottom: (10..<90).map { ($0, rows - 1 - depth) }
      }
      return cells.map { average(of: card, column: $0.column, row: $0.row) }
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

    // MARK: - Colors

    private static func isGold(_ color: [Double]) -> Bool {
      let (red, green, blue) = (color[0], color[1], color[2])
      guard red > 70, red >= green, green > blue else { return false }
      let hue = 60 * (green - blue) / (red - blue)
      return (30..<54).contains(hue) && (0.33..<0.72).contains(saturation(color))
    }

    private static func isDark(_ color: [Double]) -> Bool { (color.max() ?? 0) < 75 }

    static func isWhite(_ color: [Double]) -> Bool {
      (color.max() ?? 0) > 130 && saturation(color) < 0.2
    }

    private static func saturation(_ color: [Double]) -> Double {
      guard let high = color.max(), let low = color.min(), high > 0 else { return 0 }
      return (high - low) / high
    }
  }

  extension OfflineCatalogRow {
    /// True for cards from World Championship decks and the Pro Tour Collector Set.
    var hasGoldBorder: Bool {
      ["ptc", "wc97", "wc98", "wc99", "wc00", "wc01", "wc02", "wc03", "wc04"].contains(set.lowercased())
    }
  }
