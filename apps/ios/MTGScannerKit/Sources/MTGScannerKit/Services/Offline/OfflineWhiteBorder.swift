import Foundation

  /// The foils of Seventh to Ninth Edition have a black border, and the ordinary cards a white one. Their small print
  /// is otherwise the same.
  enum OfflineWhiteBorder {
    /// The share of white that a border needs along a side.
    private static let seen = 0.6
    /// A dark border fills more of a side than this. Around a loose crop it can lie inside a light table.
    private static let dark = 0.7
    /// Where a band of two cells can start.
    private static let edgeStarts = 0...3
    private static let darkStarts = 0...10
    /// White this far in is more than a border. In a loose crop it is the table, which hides the card's own border.
    private static let tableDepth = 0...8

    /// False also for a white border around a black frame, which looks like a black border on a light table, and for
    /// a very loose crop on one. Nil for a sideways or tiny crop. Glare or a loose crop may spoil one side.
    static func isSeen(_ card: OfflinePixels) -> Bool? {
      guard let sides = OfflineGoldBorder.sides(of: card) else { return nil }
      let white = sides.filter { side in
        edgeStarts.contains { min(side[$0].white, side[$0 + 1].white) >= seen }
      }
      let dark = sides.filter { side in
        darkStarts.contains { min(side[$0].dark, side[$0 + 1].dark) >= Self.dark }
      }
      let table = sides.filter { side in tableDepth.allSatisfy { side[$0].white >= seen } }
      return white.count >= 3 && dark.count <= 1 && table.count <= 2
    }
  }

  extension OfflineCatalogRow {
    /// True for the foils of the sets whose ordinary cards have a white border.
    var isBlackBorderedFoil: Bool {
      ["7ed", "8ed", "9ed"].contains(set.lowercased()) && collectorNumber.hasSuffix("★")
    }
  }
