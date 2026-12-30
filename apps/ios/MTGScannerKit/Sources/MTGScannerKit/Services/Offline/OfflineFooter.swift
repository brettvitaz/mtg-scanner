#if DEBUG
  import Foundation

  /// What the small print at the bottom of the card says. Each part may be missing or misread.
  struct OfflineFooter {
    private(set) var sets = Set<String>()
    private(set) var numbers = Set<String>()
    private(set) var years = Set<Int>()
    /// Normalized footer text, used to look for artist names.
    private(set) var text = ""
    /// False when the crop cuts off the area beside the collector line, where the List mark prints.
    private(set) var showsCorner = false

    private static let setCode = pattern(#"^\W*([a-z0-9](?:\s?[a-z0-9]){2,4})\s*\W{0,3}\s*en\b"#)
    private static let numberOfTotal = pattern(#"(?<![\d.])([1-9]\d{0,2}|0\d{1,3})\s?/\s?(\d{2,3})(?!\d)"#)
    private static let guildKitNumber = pattern(#"^\W*(gr\d{1,2})\s?/"#)
    private static let numberFirst = pattern(#"^\W*(\d{3,4})(?:\s+[curmlspt]\b.*)?$"#)
    private static let rarityFirst = pattern(#"^\W*[curmlspt]\s*(\d{3,4})\b"#)
    private static let yearShape = pattern(#"^((?:19|20)\d\d)$"#)
    private static let copyright = pattern(#"(wi|coas|all r|&|©|™)"#)
    private static let year = pattern(#"(?<!\d)(199\d|20[0-2]\d)(?!\d)"#)
    private static let collectorLine = pattern(#"(\d{3}|\ben\b|wi[sz])"#)

    init(_ lines: [OfflineTextLine], validSets: Set<String>, normalizer: OfflineNormalizer) {
      let footer = lines.filter { $0.y + $0.height <= 0.2 }
      for line in footer { read(line, validSets: validSets) }
      text = footer.map { normalizer.normalize($0.text) }.joined(separator: " ")
      let collector = footer.filter {
        $0.x < 0.45 && Self.first(Self.collectorLine, $0.text.lowercased()) != nil
      }
      showsCorner = collector.map(\.y).min().map { $0 >= 0.012 } ?? false
    }

    private mutating func read(_ line: OfflineTextLine, validSets: Set<String>) {
      let text = line.text.lowercased()
      if line.x < 0.42, let code = Self.first(Self.setCode, text) {
        let joined = code.filter { !$0.isWhitespace }
        if validSets.contains(joined) { sets.insert(joined) }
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
#endif
