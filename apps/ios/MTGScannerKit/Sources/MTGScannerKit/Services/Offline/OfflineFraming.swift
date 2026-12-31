#if DEBUG
  import Foundation

  /// Tells from the text whether a crop is straight and tight, so that details are where they are expected.
  /// The crop of a tilted card is its whole box when its corners weren't found.
  enum OfflineFraming {
    private static let titleLeft = 0.085...0.146
    private static let lowestTitle = 0.895
    /// How far the title may start to the right of the type line. They line up on an old-frame card.
    private static let lean = -0.012...0.03
    /// Where the star's center must be expected, from the top. A crop that is a little too long or too short hides
    /// the star. On real pictures cropped that way, it was missed only when expected above 0.831 or below 0.898.
    private static let starHeight = 0.85...0.89
    /// The star is this much farther below the type line than the title is above it.
    private static let starDistance = 0.59
    /// Keeps a title such as "Land Tax" from being taken for the type line.
    private static let typeLineHeight = 0.3...0.6
    private static let typeWords: Set = [
      "creature", "enchant", "enchantment", "instant", "sorcery", "artifact", "legendary", "land", "basic", "summon",
      "interrupt"
    ]

    /// Only for old-frame cards. A crop whose title or type line wasn't read doesn't count as tight.
    static func isTight(_ lines: [OfflineTextLine], isTitle: (String) -> Bool) -> Bool {
      guard let type = lines.first(where: { isTypeLine($0) }) else { return false }
      return lines.contains {
        titleLeft.contains($0.x) && middle($0) >= lowestTitle && lean.contains($0.x - type.x)
          && starHeight.contains(expectedStar(title: $0, type: type)) && isTitle($0.text)
      }
    }

    private static func expectedStar(title: OfflineTextLine, type: OfflineTextLine) -> Double {
      1 - middle(type) + starDistance * (middle(title) - middle(type))
    }

    /// Rules text can start with the same words, but it is a sentence.
    private static func isTypeLine(_ line: OfflineTextLine) -> Bool {
      let text = line.text.lowercased()
      let first = text.prefix { $0.isLetter }
      return typeLineHeight.contains(middle(line)) && typeWords.contains(String(first))
        && !text.contains { ".,:+".contains($0) }
    }

    private static func middle(_ line: OfflineTextLine) -> Double { line.y + line.height / 2 }
  }
#endif
