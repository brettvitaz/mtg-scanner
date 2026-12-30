#if DEBUG
  import Foundation

  /// Notices when a card came to rest over another one instead of flat on top of it. The crop then
  /// spans both cards, so the back card's title starts further right than usual, or both titles show.
  /// The limits were set on 1,904 Station scans that include eight such landings; see the plan document.
  enum OfflineLanding {
    private static let titleBottom = 0.72
    private static let secondTitleBottom = 0.65
    private static let usualIndent = 0.2
    private static let goodSimilarity: Float = 0.89

    static func isCovered(
      _ lines: [OfflineTextLine], titles: OfflineTitleIndex, confident: Bool, similarity: Float
    ) -> Bool {
      let named = lines.map { (line: $0, names: titles.exactNames($0.text)) }.filter { !$0.names.isEmpty }
      guard let top = named.max(by: { $0.line.y < $1.line.y }), top.line.y > titleBottom else { return false }
      let showsSecondTitle = named.contains {
        $0.line.y >= secondTitleBottom && $0.line.y < top.line.y - 0.04
          && abs($0.line.x - top.line.x) < 0.08 && $0.names.isDisjoint(with: top.names)
      }
      // Tokens center their titles, so only a title that starts right but stays left of center counts.
      let isIndented = top.line.x >= usualIndent && top.line.x + top.line.width / 2 < 0.45
      return showsSecondTitle || (isIndented && !confident && similarity < goodSimilarity)
    }
  }
#endif
