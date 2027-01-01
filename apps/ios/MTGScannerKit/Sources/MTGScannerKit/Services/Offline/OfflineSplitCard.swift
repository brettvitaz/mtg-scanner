#if DEBUG
  import Foundation

  /// A split card in an upright crop, with its two halves printed sideways. Old ones have small print and marks
  /// under each half. Since 2015 these stand where other cards have them, so both places are searched.
  struct OfflineSplitCard {
    private let card: OfflinePixels
    /// The left and right half, turned upright.
    let halves: [OfflinePixels]

    private static let footerRegion = [0, 0.84, 1, 1]
    private static let fewestLines = 3
    private static let sidewaysShare = 0.6

    /// Nil unless most of the text read on the card runs sideways.
    init?(_ card: OfflinePixels, lines: [OfflineTextLine]) throws {
      guard Self.sidewaysLines(lines, on: card) != nil else { return nil }
      let turned = card.turnedClockwise()
      halves = [try turned.region([0, 0, 0.5, 1]), try turned.region([0.5, 0, 1, 1])]
      self.card = card
    }

    /// Whether the sideways text runs down the crop. A split card is then upside down, but the lower half of an
    /// aftermath card is printed that way.
    static func runsDown(_ card: OfflinePixels, lines: [OfflineTextLine]) -> Bool {
      guard let sideways = sidewaysLines(lines, on: card) else { return false }
      return sideways.filter { $0.runsDown == true }.count * 2 > sideways.count
    }

    /// The card the right way up with a new search for it, when its text runs down and it looks more like a known card
    /// that way.
    static func turnedOver(
      _ card: OfflinePixels, lines: [OfflineTextLine], search: OfflineSearchResult,
      again: (OfflinePixels) throws -> OfflineSearchResult
    ) throws -> (card: OfflinePixels, search: OfflineSearchResult)? {
      guard runsDown(card, lines: lines) else { return nil }
      let turned = card.turnedOver()
      let found = try again(turned)
      return (found.bestScore ?? 0) > (search.bestScore ?? 0) ? (turned, found) : nil
    }

    /// Nil unless most of the text runs sideways. Boxes around very short text say little about its direction.
    private static func sidewaysLines(_ lines: [OfflineTextLine], on card: OfflinePixels) -> [OfflineTextLine]? {
      guard card.width <= card.height else { return nil }
      let long = lines.filter { $0.text.count >= 4 }
      let sideways = long.filter { $0.height * Double(card.height) > $0.width * Double(card.width) }
      guard sideways.count >= fewestLines, Double(sideways.count) >= sidewaysShare * Double(long.count)
      else { return nil }
      return sideways
    }

    /// The small print of both halves, placed as on an ordinary card.
    func footer(words: [String]) throws -> [OfflineTextLine] {
      try halves.flatMap { try OfflineVision.lines(in: Self.footerRegion, of: $0, words: words) }
    }

    /// The mark is printed as large as on other cards.
    func listMark(_ mark: OfflineListMark) throws -> OfflineListMark.Reading? {
      let old = try halves.first.flatMap { try mark.score($0, cardHeight: card.height) }
      return [try mark.score(card), old].compactMap { $0 }.max().map { OfflineListMark.Reading(score: $0) }
    }

    /// Both halves of a promo carry the stamp.
    func promoStamp() throws -> Double? {
      try halves.compactMap { try OfflinePromoStamp.score($0) }.max()
    }
  }
#endif
