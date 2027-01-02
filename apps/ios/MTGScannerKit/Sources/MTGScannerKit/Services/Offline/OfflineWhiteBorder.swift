import Foundation

  /// The foils of Seventh to Ninth Edition have a black border, and the ordinary cards a white one. Their small print
  /// is otherwise the same.
  enum OfflineWhiteBorder {
    /// The share of white that a border needs along a side.
    private static let seen = 0.6
    /// Where a band of two cells can start.
    private static let edgeStarts = 0...3
    /// White this far in is more than a border. In a loose crop it is the table, which hides the card's own border.
    private static let tableDepth = 0...8
    /// A black border shows along more of a side than this, even when the card is tilted.
    private static let dark = 0.4
    /// Haze and glare make black lighter, so it is compared with the white of the same side.
    private static let darkRatio = 0.5
    private static let darkLimit = 75.0
    private static let whiteDepth = 0..<5

    /// False also for a white border around a dark frame, which looks like a black border on a light table, and for
    /// a very loose crop on one. Nil for a sideways or tiny crop. Glare or a loose crop may spoil one side.
    static func isSeen(_ card: OfflinePixels) -> Bool? {
      guard let sides = OfflineGoldBorder.cells(of: card) else { return nil }
      let white = sides.map { lines in lines.map { OfflineGoldBorder.share(of: $0, where: OfflineGoldBorder.isWhite) } }
      let bordered = white.filter { side in edgeStarts.contains { min(side[$0], side[$0 + 1]) >= seen } }
      let table = white.filter { side in tableDepth.allSatisfy { side[$0] >= seen } }
      guard bordered.count >= 3, table.count <= 2 else { return false }
      return sides.filter { darkShare($0) >= dark }.count <= 1
    }

    /// How much of a side has two dark cells in a row somewhere on the way inward. In a crop that wasn't
    /// straightened, the border of a tilted card runs across the lines.
    private static func darkShare(_ lines: [[[Double]]]) -> Double {
      let brightness = lines.map { line in line.map { $0.max() ?? 0 } }
      let whites = lines[whiteDepth].joined().filter(OfflineGoldBorder.isWhite).map { $0.max() ?? 0 }.sorted()
      let limit = max(darkLimit, darkRatio * (whites.isEmpty ? 255 : whites[whites.count / 2]))
      let positions = brightness[0].indices
      let count = positions.count { position in
        zip(brightness, brightness.dropFirst()).contains { max($0[position], $1[position]) < limit }
      }
      return Double(count) / Double(positions.count)
    }
  }

  extension OfflineCatalogRow {
    /// True for the foils of the sets whose ordinary cards have a white border.
    var isBlackBorderedFoil: Bool {
      ["7ed", "8ed", "9ed"].contains(set.lowercased()) && collectorNumber.hasSuffix("★")
    }

    /// The white-bordered card with the same number as this foil.
    func isBlackBorderedFoil(of ordinary: OfflineCatalogRow) -> Bool {
      isBlackBorderedFoil && set == ordinary.set && collectorNumber == ordinary.collectorNumber + "★"
    }
  }
