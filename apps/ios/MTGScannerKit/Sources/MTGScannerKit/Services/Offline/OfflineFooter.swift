import Foundation

  /// What the small print at the bottom of the card says. Each part may be missing or misread.
  struct OfflineFooter {
    private(set) var sets = Set<String>()
    private(set) var numbers = Set<String>()
    private(set) var years = Set<Int>()
    /// From M15 on, a star between set code and language marks a foil and a dot a nonfoil card.
    private(set) var foil: Bool?
    /// Normalized footer text, used to look for artist names.
    private(set) var text = ""
    /// False when the crop cuts off the area beside the collector line, where the List mark prints.
    private(set) var showsCorner = false
    /// A © before the artist's name, and neither a year nor a set code. That is how cards looked until 1994.
    private(set) var isFromBeforeYears = false

    /// How low and how far left the small print stands when the corner is whole, and the leftmost other text, as
    /// fractions of the crop.
    private static let printBottom = 0.012
    private static let oldPrintBottom = 0.023
    private static let printLeft = 0.05
    private static let textLeft = 0.07

    private static let setCode = pattern(#"^\W*([a-z0-9](?:\s?[a-z0-9]){2,4})\s*(\W{0,3}?)\s*en\b"#)
    private static let numberOfTotal = pattern(#"(?<![\d.])([1-9]\d{0,2}|0\d{1,3})\s?/\s?(\d{2,3})(?!\d)"#)
    /// Promos such as Friday Night Magic cards end with a short number and their own set code: "8/12 F11".
    private static let promoCode = pattern(#"(?<!\d)([1-9]\d{0,2})\s?[/(]\s?\d{2,3}\s+([a-z][a-z0-9]\d)\b"#)
    private static let guildKitNumber = pattern(#"^\W*(gr\d{1,2})\s?/"#)
    private static let numberFirst = pattern(#"^\W*(\d{3,4})(?:\s+[curmlspt]\b.*)?$"#)
    private static let rarityFirst = pattern(#"^\W*[curmlspt]\s*(\d{3,4})\b"#)
    private static let yearShape = pattern(#"^((?:19|20)\d\d)$"#)
    private static let copyright = pattern(#"(wi|coas|all r|&|©|™)"#)
    private static let artistCopyright = pattern(#"(us\W{0,3}©\s*[a-z])"#)
    private static let year = pattern(#"(?<!\d)(199\d|20[0-2]\d)(?!\d)"#)
    private static let collectorLine = pattern(#"(\d{3}|\ben\b|wi[sz])"#)

    /// `halves` is the small print of a split card's halves. It says nothing about the corner, because a crop can cut
    /// off part of the mark and still show the print beside it.
    init(
      _ lines: [OfflineTextLine], halves: [OfflineTextLine] = [], validSets: Set<String>,
      normalizer: OfflineNormalizer
    ) {
      let footer = lines.filter { $0.y + $0.height <= 0.2 }
      for line in footer + halves { read(line, validSets: validSets) }
      // The code stands elsewhere on split cards, which print sideways.
      for line in lines + halves { readPromoCode(line, validSets: validSets) }
      text = (footer + halves).map { normalizer.normalize($0.text) }.joined(separator: " ")
      isFromBeforeYears = years.isEmpty && sets.isEmpty
        && footer.contains { Self.first(Self.artistCopyright, $0.text.lowercased()) != nil }
      let isUpright = { (line: OfflineTextLine) in line.width > line.height }
      // The print of a split card whose text runs down stands here sideways, away from the corner of the mark.
      showsCorner = Self.showsCorner(
        footer: footer.filter(isUpright), body: lines.filter { $0.y + $0.height > 0.2 || !isUpright($0) })
    }

    /// How high the lowest line of upright small print stands, as a fraction of the crop.
    static func printHeight(_ lines: [OfflineTextLine]) -> Double? {
      collectorLines(lines.filter { $0.y + $0.height <= 0.2 && $0.width > $0.height }).map(\.y).min()
    }

    private static func collectorLines(_ footer: [OfflineTextLine]) -> [OfflineTextLine] {
      footer.filter { $0.x < 0.45 && first(collectorLine, $0.text.lowercased()) != nil }
    }

    private static func showsCorner(footer: [OfflineTextLine], body: [OfflineTextLine]) -> Bool {
      let collector = collectorLines(footer)
      // Before 2015 the print stood higher above the lower edge of the mark.
      let room = { (line: OfflineTextLine) in
        line.y - (line.text.lowercased().contains(/wi[sz]/) ? oldPrintBottom : printBottom)
      }
      guard let least = collector.map(room).min(), least >= 0 else { return false }
      // The mark stands left of all text, so the crop cuts it off first.
      return collector.allSatisfy { $0.x >= printLeft }
        && body.filter { $0.text.count >= 4 }.allSatisfy { $0.x >= textLeft }
    }

    private mutating func read(_ line: OfflineTextLine, validSets: Set<String>) {
      let text = line.text.lowercased()
      if line.x < 0.42, let match = Self.matches(Self.setCode, text).first {
        let joined = match[0].filter { !$0.isWhitespace }
        if validSets.contains(joined) {
          sets.insert(joined)
          readFinish(match[1])
        }
      }
      for match in Self.matches(Self.numberOfTotal, text) where (Int(match[1]) ?? 0) >= 40 {
        numbers.insert(Self.withoutLeadingZeros(match[0]))
      }
      if let number = Self.first(Self.guildKitNumber, text) { numbers.insert(number) }
      if line.x < 0.45,
        let number = Self.first(Self.numberFirst, text) ?? Self.first(Self.rarityFirst, text),
        Self.first(Self.yearShape, number) == nil {
        numbers.insert(Self.withoutLeadingZeros(number))
      }
      if Self.first(Self.copyright, text) != nil,
        let latest = Self.matches(Self.year, text).compactMap({ Int($0[0]) }).max() {
        years.insert(latest)
      }
    }

    private mutating func readPromoCode(_ line: OfflineTextLine, validSets: Set<String>) {
      for match in Self.matches(Self.promoCode, line.text.lowercased()) {
        let set = match[1].replacingOccurrences(of: "o", with: "0")
        guard validSets.contains(set) else { continue }
        sets.insert(set)
        numbers.insert(match[0])
      }
    }

    /// A blurred star can pass for a dot, but a dot is not read as a star, so any star wins.
    private mutating func readFinish(_ separator: String) {
      if separator.contains(where: { "*★☆".contains($0) }) {
        foil = true
      } else if foil == nil, separator.contains(where: { "•·-".contains($0) }) {
        foil = false
      }
    }

    static func withoutLeadingZeros(_ number: String) -> String {
      let trimmed = String(number.drop { $0 == "0" })
      return trimmed.isEmpty ? "0" : trimmed
    }

    // MARK: - Patterns

    private static func pattern(_ source: String) -> NSRegularExpression? {
      try? NSRegularExpression(pattern: source)
    }

    private static func first(_ expression: NSRegularExpression?, _ text: String) -> String? {
      matches(expression, text).first?.first
    }

    /// The capture groups of every match.
    private static func matches(_ expression: NSRegularExpression?, _ text: String) -> [[String]] {
      let range = NSRange(text.startIndex..., in: text)
      return (expression?.matches(in: text, range: range) ?? []).map { match in
        (1..<match.numberOfRanges).map { group in
          Range(match.range(at: group), in: text).map { String(text[$0]) } ?? ""
        }
      }
    }
  }
