#if DEBUG
  import Foundation

  /// Tells from the text whether a crop is straight and tight, so that details are where they are expected.
  /// The crop of a tilted card is its whole box when its corners weren't found.
  enum OfflineFraming {
    private static let titleLeft = 0.085...0.146
    private static let lowestTitle = 0.895
    /// How far the title may start to the right of the type line. They line up on an old-frame card.
    private static let lean = -0.012...0.03
    private static let typeLineHeight = 0.25...0.6
    private static let typeWords = [
      "creature", "enchant", "instant", "sorcery", "artifact", "legendary", "land", "basic", "summon", "interrupt"
    ]

    /// Only for old-frame cards. A crop whose title or type line wasn't read doesn't count as tight.
    static func isTight(_ lines: [OfflineTextLine], isTitle: (String) -> Bool) -> Bool {
      guard let type = lines.first(where: { isTypeLine($0) }) else { return false }
      return lines.contains {
        titleLeft.contains($0.x) && middle($0) >= lowestTitle && lean.contains($0.x - type.x) && isTitle($0.text)
      }
    }

    private static func isTypeLine(_ line: OfflineTextLine) -> Bool {
      let text = line.text.lowercased()
      return typeLineHeight.contains(middle(line)) && typeWords.contains { text.hasPrefix($0) }
    }

    private static func middle(_ line: OfflineTextLine) -> Double { line.y + line.height / 2 }
  }
#endif
